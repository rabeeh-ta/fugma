import Foundation
import FigCodec

/// figtool folder makingtest [design.fig] : components, variants and properties made from nothing, changed, undone, done again, exported and opened again.
/// With a design, whole sets of it are worked on too.
func makingTest(_ dir: URL, _ design: URL?) throws {
  var ok = 0, bad = 0; func check(_ w: String, _ b: Bool) { if b { ok += 1 } else { bad += 1; print("FAIL", w) } }
  func refused(_ w: String, _ f: () throws -> Void) { do { try f(); check(w + " is refused", false) } catch is Refusal { ok += 1 } catch { check(w + " is refused in words: \(error)", false) } }
  let fm = FileManager.default; try fm.createDirectory(at: dir, withIntermediateDirectories: true)
  let u = dir.appendingPathComponent("making.fig"), v = dir.appendingPathComponent("making-out.fig"); defer { try? fm.removeItem(at: u); try? fm.removeItem(at: v) }
  try Blank.write(to: u); let g = try Engine(u), s = g.scene, p = try s.page(0); s.shown = p
  func r(_ x: Int, _ y: Int, _ w: Int, _ h: Int) -> CGRect { CGRect(x: x, y: y, width: w, height: h) }
  func tell(_ e: Engine, _ n: Node, _ deep: Int = 0) -> String { let z = n.p.size ?? .zero, t = n.p.transform ?? .identity
    var o = String(repeating: " ", count: deep) + "\(n.p.type ?? "") \(n.p.name ?? "") \(n.p.text ?? "") \(n.p.visible != false) \(Int(t.tx)),\(Int(t.ty)) \(Int(z.width))x\(Int(z.height)) \(n.p.fills?.first?.color ?? [])"
    if n.p.type == "INSTANCE" { o += e.scene.properties(n).map { " \($0.name)=\($0.value.map { v in if case .component(let i) = v { return e.scene.componentName(i) }; return "\(v)" } ?? "-")" }.joined() + e.scene.variantAxes(n).map { " \($0.name)=\($0.now)/\($0.values)" }.joined() }
    if n.p.type == "SYMBOL" || e.scene.isVariantSet(n) { o += e.scene.mainProperties(n).map { " [\($0.name) \($0.kind) \($0.links)]" }.joined() + e.scene.variantGrid(n).map { " <\($0.name) \($0.values) \($0.now)>" }.joined() }
    return o + "\n" + n.children.map { tell(e, $0, deep + 1) }.joined() }
  func now(_ e: Engine, _ page: Node? = nil) throws -> String { try tell(e, page ?? e.scene.page(0)) }
  func same(_ w: String) throws { check(w + ": what is shown is what the records say", try now(g, p) == now(g)) }
  var steps: [Step] = []; @discardableResult func did(_ w: String, _ x: Step) throws -> Step { steps.append(x); check(w + " did something", !x.isEmpty); try same(w); return x }
  func text(_ t: String, _ n: Node, _ x: CGFloat, _ y: CGFloat) throws -> Node { var m = TextModel(); m.base.size = 14; m.autoSize = 1; m.replace(0..<0, with: t, style: 0); return try s.createText(m, in: n, at: CGPoint(x: x, y: y)) }
  func paint(_ n: Node, _ c: [CGFloat]) throws -> Step { try s.change([(n, [.fill(c)])]) }
  func inside(_ n: Node, _ name: String) -> Node? { n.children.first { $0.p.name == name } }
  let start = try now(g)

  // One component, from a frame, a group and plain layers
  var frame: Node!, box: Node!, label: Node!, icons: [Node] = []
  try did("drawing", s.recorded { frame = try s.create("FRAME", name: "Card", in: p, frame: r(0, 0, 200, 80)); box = try s.create("ROUNDED_RECTANGLE", name: "Box", in: frame, frame: r(10, 10, 60, 60)); label = try text("Hello", frame, 80, 20)
    for k in 0..<2 { icons.append(try s.create("ELLIPSE", name: "Icon \(k)", in: p, frame: r(400 + 60 * k, 0, 24, 24))) } })
  let id = s.guid(of: frame.index); let (a, card) = try s.makeComponent([frame]); try did("a component from a frame", a)
  check("it is the same layer", card === frame && s.guid(of: card.index) == id && card.p.type == "SYMBOL" && s.kind(card.index) == "SYMBOL"); check("in the list of the page", p.children.contains { $0 === card })
  refused("a component from a component") { _ = try s.makeComponent([card]) }; refused("a component in a component") { _ = try s.makeComponent([box]) }
  var marks: [Node] = []; for i in icons { let (x, m) = try s.makeComponent([i]); marks.append(m); try did("a component from a shape", x) }
  check("named after the shape", marks.map { $0.p.name ?? "" } == ["Icon 0", "Icon 1"])
  let (c1, one) = try s.placeCopy(of: card.index, in: p, at: CGPoint(x: 100, y: 240)); try did("placing a copy", c1)
  check("a copy looks the same", one.p.type == "INSTANCE" && one.children.map { $0.p.name ?? "" } == ["Box", "Hello"] && one.p.transform?.tx == 0 && one.p.transform?.ty == 200)
  let (c2, two) = try s.duplicate([card], by: CGPoint(x: 0, y: 300)); try did("duplicating a component", c2); check("gives a copy", two.first?.p.type == "INSTANCE")
  refused("a component inside itself") { _ = try s.placeCopy(of: card.index, in: card, at: .zero) }
  try did("a colour", paint(box, [1, 0, 0])); check("copies follow", inside(one, "Box")?.p.fills?.first?.color.first == 1 && two[0].children.first?.p.fills?.first?.color.first == 1)
  let (c3, icon) = try s.placeCopy(of: marks[0].index, in: card, at: CGPoint(x: 40, y: 40)); try did("a component inside another", c3); check("copies have it too", one.children.count == 3)

  // Properties
  let (d1, words) = try s.makeProperty(label, .text, name: "Label"); try did("a text property", d1); let (d2, shown) = try s.makeProperty(box, .visible, name: "Has box"); try did("a yes or no property", d2); let (d3, which) = try s.makeProperty(icon, .component, name: "Icon"); try did("a choice of component", d3)
  check("copies have them", s.properties(one).map(\.name) == ["Label", "Has box", "Icon"]); check("with values", s.properties(one).map(\.value) == [.text("Hello"), .bool(true), .component(marks[0].index)]); check("links are told", s.linkFields(label).first { $0.field == .text }?.now == words && s.mainProperties(card).allSatisfy { $0.links == 1 })
  try did("words of one copy", s.setProperty(one, s.properties(one)[0].id, .text("Mine"))); check("one copy says so", one.children.contains { $0.p.text == "Mine" } && !two[0].children.contains { $0.p.text == "Mine" })
  // Words typed straight into a copy: the property tells what the copy says.
  do { let t = two[0].children.first { $0.p.type == "TEXT" }!; var m = try s.textModel(t); m.replace(0..<m.chars.count, with: "Typed here", style: 0); let x = m, st = try s.changeText(t) { try $0.write(t, x) }
    check("words typed into a copy show in its property", s.properties(two[0])[0].value == .text("Typed here") && s.properties(two[0])[0].changed); check("not in another copy's", s.properties(one)[0].value == .text("Mine"))
    let over = try s.setProperty(two[0], s.properties(two[0])[0].id, .text("Set there")); check("the property then sets them", two[0].children.contains { $0.p.text == "Set there" } && s.properties(two[0])[0].value == .text("Set there"))
    _ = s.revert(over, g.archive); check("undone, typed again", s.properties(two[0])[0].value == .text("Typed here")); _ = s.revert(st, g.archive); check("undone", s.properties(two[0])[0].value == .text("Hello") && !s.properties(two[0])[0].changed) }
  try did("hiding in one copy", s.setProperty(one, s.properties(one)[1].id, .bool(false))); check("it is hidden", inside(one, "Box")?.p.visible == false)
  try did("another component in one copy", s.setProperty(one, s.properties(one)[2].id, .component(marks[1].index))); check("it shows that", one.children.contains { s.component(of: $0) == marks[1].index })
  try did("a new standard", s.setStandard(card, words, .text("Welcome"))); check("the component shows it", label.p.text == "Welcome"); check("copies too, except the one with its own", two[0].children.contains { $0.p.text == "Welcome" } && one.children.contains { $0.p.text == "Mine" })
  var m = try s.textModel(label); m.replace(0..<m.chars.count, with: "By hand", style: 0); let typed = m; try did("typing in the component", s.changeText(label) { try $0.write(label, typed) }); check("is the new standard", s.mainProperties(card).first?.value == .text("By hand"))
  func follows(_ w: String, _ n: Node, _ t: String, _ id: GUID?) { check(w + ": still follows the property", id != nil && s.linkFields(n).first { $0.field == .text }?.now == id); check(w + ": a copy without words of its own shows it", two[0].children.contains { $0.p.text == t }); check(w + ": a copy keeps its own words", one.children.contains { $0.p.text == "Mine" } && s.properties(one).first?.value == .text("Mine")) }
  follows("typing", label, "By hand", words); let half = try s.textModel(label); try did("typing in part of it", s.changeText(label) { var q = half; q.replace(0..<2, with: "Typed by", style: 0); try $0.write(label, q) }); follows("typing in part", label, "Typed by hand", words); check("the standard goes along", s.mainProperties(card).first?.value == .text("Typed by hand"))
  try did("renaming a property", s.renameProperty(card, shown, to: "Boxed")); check("copies know the name", s.properties(one).map(\.name).contains("Boxed")); refused("a name twice") { _ = try s.renameProperty(card, shown, to: "Icon") }; refused("no name") { _ = try s.renameProperty(card, shown, to: " ") }
  try did("a new standard component", s.setStandard(card, which, .component(marks[1].index))); check("shown", s.component(of: icon) == marks[1].index)

  // Variants
  let (e1, second) = try s.addVariant(card); try did("a variant", e1); guard let set = card.parent, s.isVariantSet(set) else { print("FAIL no set"); exit(1) }
  check("a set around both", set.children.count == 2 && second.parent === set && s.variantGrid(second).map(\.now) == ["Variant2"]); check("the properties are the set's", s.mainProperties(set).map(\.name) == ["Label", "Boxed", "Icon"] && s.mainProperties(set).allSatisfy { $0.links == 2 })
  check("copies kept their values", s.properties(one).map(\.value) == [.text("Mine"), .bool(false), .component(marks[1].index)]); check("a copy can be switched", s.variantAxes(one).first?.values == ["Default", "Variant2"])
  if let other = second.children.first(where: { $0.p.type == "TEXT" }) { let q0 = try s.textModel(other), ids = [label, other].map { n in s.linkFields(n).first { $0.field == .text }?.now }; try did("typing in the other variant", s.changeText(other) { var q = q0; q.replace(0..<q.chars.count, with: "Both", style: 0); try $0.write(other, q) }); check("both variants say it", label.p.text == "Both" && other.p.text == "Both"); check("the set has it as standard", s.mainProperties(set).first?.value == .text("Both") && s.mainProperties(set).first?.links == 2); follows("typing in a variant", label, "Both", ids[0]); follows("typing in a variant, the one typed in", other, "Both", ids[1]) } else { check("the variant has the text", false) }
  try did("a colour for the variant", paint(second.children.first { $0.p.name == "Box" }!, [0, 0, 1]))
  if let to = s.variant(one, "Property 1", "Variant2") { try did("switching", s.swap(one, to: to)) } else { check("the other variant is found", false) }
  check("its values stay", s.properties(one).map(\.value) == [.text("Mine"), .bool(false), .component(marks[1].index)] && one.children.contains { $0.p.text == "Mine" }); check("and its colour is the variant's", inside(one, "Box")?.p.fills?.first?.color[2] == 1)
  try did("a property name", s.renameAxis(set, "Property 1", to: "State")); try did("a value name", s.renameValue(set, "State", "Variant2", to: "Hover")); check("names follow", second.p.name == "State=Hover" && s.variantAxes(one).map(\.now) == ["Hover"])
  try did("another variant property", s.addAxis(set, "Size")); let (e2, third) = try s.addVariant(second); try did("a third variant", e2); try did("its size", s.setValue(third, "Size", "Large")); try did("its state", s.setValue(third, "State", "Hover")); check("both say so", third.p.name == "State=Hover, Size=Large")
  refused("two alike") { _ = try s.setValue(third, "Size", "Default") }; refused("leaving two alike") { _ = try s.removeAxis(set, "Size") }
  if let x = try s.renameVariant(third, "State=Pressed, Size=Large") { try did("typing a variant's name", x) }; check("values from the name", s.variantGrid(third).map(\.now) == ["Pressed", "Large"]); refused("a name that says nothing") { _ = try s.renameVariant(third, "Big one") }
  try did("words in all variants", s.setStandard(set, words2(s, set), .text("Everywhere"))); check("each shows them", set.children.allSatisfy { $0.children.contains { $0.p.text == "Everywhere" } })
  try did("deleting a variant", s.delete([third])); check("the set forgets its values", s.variantGrid(set).map(\.values) == [["Default", "Hover"], ["Default"]]); try did("a property less", s.removeAxis(set, "Size")); check("names are short again", second.p.name == "State=Hover")
  try did("deleting a property", s.deleteProperty(set, s.mainProperties(set).first { $0.name == "Boxed" }!.id)); check("layers let go", set.children.allSatisfy { $0.children.allSatisfy { !s.linkFields($0).contains { $0.field == .visible && $0.now != nil } } } && s.properties(one).map(\.name) == ["Label", "Icon"])
  let (f1, pair) = try s.combine(marks); try did("combining", f1); check("values from the names", s.variantGrid(pair).map(\.values) == [["Icon 0", "Icon 1"]] && pair.children.count == 2); refused("combining a set") { _ = try s.combine(marks) }
  check("copies of them still work", one.children.contains { s.component(of: $0) == marks[1].index })
  let (h1, slotted) = try { () -> (Step, Node) in var n: Node!; let x = try s.recorded { n = try s.create("FRAME", name: "Panel", in: p, frame: r(0, 700, 300, 200)); let hole = try s.create("FRAME", name: "Hole", in: n, frame: r(10, 10, 100, 100)); _ = try s.makeComponent([n]); _ = try s.makeProperty(hole, .slot, name: "Contents") }; return (x, n) }(); try did("a slot", h1); check("the slot is a property", s.mainProperties(slotted).first?.kind == .slot)

  // Ids like the ones in files made elsewhere
  check("ids from names", s.idsFit(set.index) && s.idsFit(pair.index))
  // Size
  let small = one.p.size, whole = two[0].p.size; if small == whole, let main = set.children.first(where: { $0.index == s.component(of: two[0]) }) { let old = main.p.size!; try did("a larger component", s.change([(main, [.resize(CGSize(width: old.width + 40, height: old.height))])])); check("copies of its size grow too", two[0].p.size?.width == old.width + 40 && one.p.size == small) } else { check("sizes to begin with", false) }
  // Out and in again
  let last = try now(g); try s.export(from: g.archive, to: v); do { let e = try Engine(v); let back = try now(e); check("exported and opened the same", back == last); if back != last { for (x, y) in Swift.zip(last.split(separator: "\n"), back.split(separator: "\n")) where x != y { print(" was", x, "\n now", y) } }; check("the list of components", { let f = FileSearch(e.scene); f.prepare(); return Set(e.scene.components(f).map { "\($0.name) \($0.variants)" }) }() == Set(["Card 2", "Icon 0 2", "Panel 0"])); e.stop() }
  check("the list before exporting", { let f = FileSearch(s); f.prepare(); return Set(s.components(f).map { "\($0.name) \($0.variants)" }) }() == Set(["Card 2", "Icon 0 2", "Panel 0"]))
  // The way to a component: the sections around it, then the frame at the top, and nothing deeper.
  do { let st = try s.recorded { let outer = try s.create("SECTION", name: "Icons", in: p, frame: CGRect(x: 5000, y: 5000, width: 900, height: 600)), inner = try s.create("SECTION", name: "16", in: outer, frame: CGRect(x: 20, y: 20, width: 600, height: 400)), top = try s.create("FRAME", name: "Row", in: inner, frame: CGRect(x: 20, y: 20, width: 300, height: 200)), low = try s.create("FRAME", name: "Deep", in: top, frame: CGRect(x: 10, y: 10, width: 200, height: 100))
      for (k, q) in [outer, inner, top, low].enumerated() { let f = try s.create("FRAME", name: "Place \(k)", in: q, frame: CGRect(x: 5, y: 5, width: 20, height: 20)); _ = try s.makeComponent([f]) } }
    let f = FileSearch(s); f.prepare(); let ways = Dictionary(uniqueKeysWithValues: s.components(f).filter { $0.name.hasPrefix("Place") }.map { ($0.name, $0.rooms.map(\.name)) }); check("where components live", ways == ["Place 0": ["Icons"], "Place 1": ["Icons", "16"], "Place 2": ["Icons", "16", "Row"], "Place 3": ["Icons", "16", "Row"]]); _ = s.revert(st, g.archive) }
  // All the way back and forth
  var undone: [Step] = []; for x in steps.reversed() { undone.append(s.revert(x, g.archive)) }; check("undone to the start", try now(g, p) == start && now(g) == start && !s.doc.hasChanges)
  for x in undone.reversed() { _ = s.revert(x, g.archive) }; check("done again", try now(g) == last); try same("after doing all again"); g.stop()
  try hugging(dir, check)
  try crowded(dir, check)
  try many(dir, check)
  if let design { try makingIn(design, v, check) }
  print(ok, "passed,", bad, "failed"); if bad > 0 { exit(1) }
}
/// Components as large as what they hold: copies with the same words grow along, copies with their own are arranged from those, ones of a fixed size follow the component.
/// On the page of the components and on another one, alone and inside other components, after undo and after export.
private func hugging(_ dir: URL, _ check: (String, Bool) -> Void) throws {
  let u = dir.appendingPathComponent("hug.fig"), v = dir.appendingPathComponent("hug-out.fig"); defer { for x in [u, v] { try? FileManager.default.removeItem(at: x) } }
  try Blank.write(to: u); let g = try Engine(u), s = g.scene, p = try s.page(0); s.shown = p; s.held = { _ in false }; defer { g.stop() }; _ = try s.addPage("Other", at: 1); let q = try s.page(1)
  func text(_ t: String, _ n: Node, _ x: CGFloat) throws -> Node { var m = TextModel(); m.base.size = 14; m.autoSize = 1; m.replace(0..<0, with: t, style: 0); return try s.createText(m, in: n, at: CGPoint(x: x, y: 10)) }
  func row(_ n: Node) throws { _ = try s.change([(n, [.flow(.direction(1))])]); _ = try s.change([(n, [.flow(.gap(8)), .flow(.pads([10, 6, 10, 6])), .flow(.size(0, .hug)), .flow(.size(1, .hug))])]) }
  func box(_ n: Node, _ name: String, _ x: Int) throws -> Node { try s.create("ROUNDED_RECTANGLE", name: name, in: n, frame: CGRect(x: x, y: 8, width: 16, height: 16)) }
  func say(_ t: Node, _ w: String) throws -> Step { let m = try s.textModel(t); return try s.changeText(t) { var k = m; k.replace(0..<k.chars.count, with: w, style: k.ids.first ?? 0); try $0.write(t, k) } }
  func first(_ n: Node, _ type: String) -> Node { func go(_ n: Node) -> Node? { for k in n.children { if k.p.type == type { return k }; if let f = go(k) { return f } }; return nil }; return go(n)! }
  func wide(_ n: Node) -> CGFloat { n.p.size?.width ?? 0 }
  // Every frame in a layer is where its contents put it, and nothing sticks out.
  func tidy(_ n: Node) -> Bool { (n.p.stack == nil || Solver.agrees(n)) && n.children.allSatisfy(tidy) }
  let button = try s.create("FRAME", name: "Button", in: p, frame: CGRect(x: 0, y: 0, width: 120, height: 32)); let icon = try box(button, "Start", 4), label = try text("Send", button, 30); _ = try box(button, "End", 90); try row(button); _ = try s.makeComponent([button]); _ = try s.makeProperty(label, .text, name: "Label")
  let card = try s.create("FRAME", name: "Card", in: p, frame: CGRect(x: 0, y: 100, width: 300, height: 60)); _ = try s.placeCopy(of: button.index, in: card, at: CGPoint(x: 60, y: 120)); _ = try box(card, "Dot", 200); try row(card); _ = try s.makeComponent([card])
  let plate = try s.create("FRAME", name: "Plate", in: p, frame: CGRect(x: 0, y: 200, width: 100, height: 40)); let word = try text("Fixed", plate, 8); _ = try s.makeComponent([plate]); _ = try s.makeProperty(word, .text, name: "Word")
  func place(_ m: Node, _ at: Int, _ o: Node, _ own: String?) throws -> Node { let n = try s.placeCopy(of: m.index, in: o, at: CGPoint(x: 800 + 300 * (at % 2), y: 60 + 60 * at)).1; if let own { _ = try say(first(n, "TEXT"), own) }; return n }
  var at = 0; func pair(_ m: Node, _ o: Node) throws -> (same: Node, own: Node) { at += 2; return (try place(m, at, o, nil), try place(m, at + 1, o, "My own words")) }
  let near = (try pair(button, p), try pair(card, p), try pair(plate, p)), far = (try pair(button, q), try pair(card, q), try pair(plate, q)); let ids = [near.0, near.1, near.2, far.0, far.1, far.2].flatMap { [s.id($0.same), s.id($0.own)] }
  func now(_ s: Scene) throws -> [Node] { try ids.map { try s.lookUp($0)!.node } }; func tell(_ n: Node) -> String { "\(n.p.type ?? "") \(n.p.text ?? "") \(n.p.glyphs?.count ?? -1) \(n.p.size ?? .zero) \(n.p.transform ?? .identity)\n" + n.children.map(tell).joined() }
  func all(_ s: Scene) throws -> String { try (now(s) + [button, card, plate].map { try s.lookUp(s.id($0))!.node }).map(tell).joined() }
  // Typing inside a copy in a copy leaves the outer one as it is. In real files it is in order, so it is put in order here first.
  for w in [17, 16] { _ = try s.change([(icon, [.resize(CGSize(width: w, height: 16))])]) }
  check("hugging: in order to begin with", try now(s).allSatisfy(tidy) && tidy(card)); check("hugging: own words make a copy wider", wide(near.0.own) > wide(near.0.same) && wide(near.0.same) == wide(button))
  func each(_ w: String, _ f: () throws -> Step, _ ok: (_ was: [CGFloat], _ is: [CGFloat], _ by: CGFloat, _ outer: CGFloat, _ plate: CGFloat) -> Bool) throws {
    let was = try now(s).map(wide), old = [button, card, plate].map(wide), before = try all(s), x = try f(), after = try now(s), d = zip3([button, card, plate].map(wide), old)
    let good = ok(was, after.map(wide), d[0], d[1], d[2]); check("hugging, \(w): sizes", good); if !good { print("  was", was, "\n  is ", after.map(wide), "\n  components by", d) }
    check("hugging, \(w): all in order", after.allSatisfy(tidy) && tidy(button) && tidy(card)); check("hugging, \(w): the window agrees", [near.0.same, near.0.own, near.1.same, near.1.own, near.2.same, near.2.own].map(tell) == after.prefix(6).map(tell))
    let done = try all(s); try s.export(from: g.archive, to: v); let e = try Engine(v); check("hugging, \(w): the same after export", try all(e.scene) == done); e.stop()
    let back = s.revert(x, g.archive); check("hugging, \(w): undone", try all(s) == before && near.0.own.p.size?.width == was[1]); _ = s.revert(back, g.archive); check("hugging, \(w): done again", try all(s) == done) }
  func like(_ a: CGFloat, _ b: CGFloat) -> Bool { abs(a - b) < 0.06 }
  func moved(_ was: [CGFloat], _ is: [CGFloat], _ by: [CGFloat]) -> Bool { by.indices.allSatisfy { like(`is`[$0] - was[$0], by[$0]) && like(`is`[$0 + 6] - was[$0 + 6], by[$0]) } }
  try each("longer words", { try say(label, "Send everything now") }) { a, b, by, up, _ in by > 20 && like(up, by) && moved(a, b, [by, 0, up, 0, 0, 0]) }
  try each("shorter words", { try say(label, "Go") }) { a, b, by, up, _ in by < -20 && like(up, by) && moved(a, b, [by, 0, up, 0, 0, 0]) }
  try each("a wider part", { try s.change([(icon, [.resize(CGSize(width: 30, height: 16))])]) }) { a, b, by, up, _ in like(by, 14) && like(up, by) && moved(a, b, [by, by, by, by, 0, 0]) }
  try each("a wider gap", { try s.change([(button, [.flow(.gap(12))])]) }) { a, b, by, up, _ in like(by, 8) && moved(a, b, [by, by, by, by, 0, 0]) }
  try each("a fixed size", { try s.change([(plate, [.resize(CGSize(width: 160, height: 40))])]) }) { a, b, _, _, by in by == 60 && moved(a, b, [0, 0, 0, 0, 60, 60]) }
  func back(_ n: Node) throws -> Step { try s.reset(n, s.differences(n)) }
  try each("words in a fixed size", { try say(word, "Fixed as before") }) { a, b, _, _, by in by == 0 && moved(a, b, [0, 0, 0, 0, 0, 0]) }
  // The words of the property, and then taking back everything that differs.
  let label2 = s.properties(near.0.same).first { $0.name == "Label" }!.id
  try each("a longer property", { try s.setProperty(near.0.same, label2, .text("Send all of it right now")) }) { a, b, _, _, _ in b[0] > a[0] + 20 && b.dropFirst().elementsEqual(a.dropFirst()) }
  try each("taken back", { try back(near.0.same) }) { _, b, _, _, _ in like(b[0], wide(button)) }
  try each("own words taken back", { try back(near.0.own) }) { _, b, _, _, _ in like(b[1], wide(button)) }
}
/// One change to several texts, on the page and in an auto layout frame.
private func crowded(_ dir: URL, _ check: (String, Bool) -> Void) throws {
  let u = dir.appendingPathComponent("crowd.fig"), v = dir.appendingPathComponent("crowd-out.fig"); defer { for x in [u, v] { try? FileManager.default.removeItem(at: x) } }
  try Blank.write(to: u); let g = try Engine(u), s = g.scene, p = try s.page(0); s.shown = p; defer { g.stop() }
  func text(_ t: String, _ z: CGFloat, _ n: Node) throws -> Node { var m = TextModel(); m.base.size = z; m.autoSize = 1; m.replace(0..<0, with: t, style: 0); return try s.createText(m, in: n, at: CGPoint(x: 10, y: z * 4)) }
  let row = try s.create("FRAME", name: "Row", in: p, frame: CGRect(x: 0, y: 200, width: 200, height: 60)), a = try text("One", 12, p), b = try text("Two", 20, row), c = try text("Three", 30, row)
  _ = try s.change([(row, [.flow(.direction(1))])]); _ = try s.change([(row, [.flow(.size(0, .hug)), .flow(.size(1, .hug))])]); let l = [a, b, c], wide = row.p.size!.width
  func sizes(_ s: Scene) throws -> [CGFloat] { try l.map { try s.textModel(try s.lookUp(s.id($0))!.node).base.size } }
  let x = try s.changeTexts(l) { _ in .size(40) }; check("several texts: the size", try sizes(s) == [40, 40, 40]); check("several texts: the frame follows", row.p.size!.width > wide + 20 && Solver.agrees(row))
  try s.export(from: g.archive, to: v); let e = try Engine(v); check("several texts: after export", try sizes(e.scene) == [40, 40, 40]); e.stop()
  let back = s.revert(x, g.archive); check("several texts: undone at once", try sizes(s) == [12, 20, 30] && row.p.size!.width == wide); _ = s.revert(back, g.archive); check("several texts: done again", try sizes(s) == [40, 40, 40])
  _ = try s.changeTexts(l) { $0.text == "Two" ? nil : .alignH(1) }; check("several texts: one left out", try l.map { try s.textModel($0).alignH } == [1, 0, 1])
}
private func zip3(_ a: [CGFloat], _ b: [CGFloat]) -> [CGFloat] { a.indices.map { a[$0] - b[$0] } }

/// One component with 19,000 copies on the page.
private func many(_ dir: URL, _ check: (String, Bool) -> Void) throws {
  let u = dir.appendingPathComponent("many.fig"); defer { try? FileManager.default.removeItem(at: u) }; try Blank.write(to: u); let g = try Engine(u), s = g.scene, p = try s.page(0); s.shown = p; s.held = { _ in false }; defer { g.stop() }
  let f = try s.create("FRAME", name: "Many", in: p, frame: CGRect(x: 0, y: 0, width: 80, height: 40)); for k in 0..<4 { _ = try s.create("ROUNDED_RECTANGLE", name: "Part \(k)", in: f, frame: CGRect(x: 4 + 18 * k, y: 4, width: 14, height: 30)) }
  _ = try s.makeComponent([f]); let holder = try s.create("FRAME", name: "Rows", in: p, frame: CGRect(x: 0, y: 100, width: 19000, height: 9000)); _ = try s.placeCopy(of: f.index, in: holder, at: CGPoint(x: 40, y: 120)); var all = holder.children
  while all.count < 19_000 { let (_, n) = try s.duplicate(Array(all.prefix(19_000 - all.count)), by: CGPoint(x: Double(all.count % 7) * 90 + 90, y: Double(all.count / 500) * 10)); all += n }
  func read() { for n in all { _ = n.children } }; func time(_ w: String, _ f: () throws -> Step) rethrows -> Step { let t = Date(), x = try f(); print(String(format: "  %@: %.1f ms", w, Date().timeIntervalSince(t) * 1000)); return x }
  read(); print(all.count, "copies"); let part = f.children[1]
  for turn in 0..<2 { let x = try time("a part changes") { try s.change([(part, [.fill([0, CGFloat(turn), 1, 1])])]) }; check("the last copy shows it", all.last?.children[1].p.fills?.first?.color[2] == 1); read(); let back = time("undone") { s.revert(x, g.archive) }; check("and not after undo", all.last?.children[1].p.fills?.first?.color[2] != 1); read(); _ = back
    let y = try time("the component itself changes") { try s.change([(f, [.opacity(0.5)])]) }; check("the last copy is faint", all.last?.p.opacity == 0.5); read(); _ = time("undone") { s.revert(y, g.archive) }; check("and not after undo", all.last?.p.opacity == 1); read() }
  // As in the window: what is in view first
  s.near = { CGRect(x: 0, y: 0, width: 1500, height: 1000) }; let base = all.last?.children[1].p.fills?.first?.color[2]
  let y = try time("a part changes, copies in view first") { try s.change([(part, [.fill([0, 0, 1, 1])])]) }; print("  waiting:", s.waiting.count); check("some wait", s.waiting.count > 1000); check("the first has it", all[0].children[1].p.fills?.first?.color[2] == 1)
  let b = time("undone") { s.revert(y, g.archive) }; let c = time("done again") { s.revert(b, g.archive) }; var turns = 0; while s.catchUp(for: 0.005) { turns += 1 }; print("  the rest in \(turns) turns"); check("all have it", all.allSatisfy { $0.children[1].p.fills?.first?.color[2] == 1 })
  _ = s.revert(c, g.archive); let e = try time("the component itself, copies in view first") { try s.change([(f, [.opacity(0.5)])]) }; s.catchUp(); check("all are faint, and the part is as before", all.allSatisfy { $0.p.opacity == 0.5 && $0.children[1].p.fills?.first?.color[2] == base }); _ = s.revert(e, g.archive); s.catchUp(); s.near = nil; read()
  let z = try time("its size changes") { try s.change([(f, [.resize(CGSize(width: 100, height: 40))])]) }; check("the last copy grew", all.last?.p.size?.width == 100); _ = time("undone") { s.revert(z, g.archive) }; check("and shrank again", all.last?.p.size?.width == 80)
}
private func words2(_ s: Scene, _ set: Node) -> UInt64 { s.mainProperties(set).first { $0.kind == .text }!.id }

/// The same on a real design: its sets are told right, one frame of it becomes a component and goes back, and nothing else changes.
private func makingIn(_ u: URL, _ out: URL, _ check: (String, Bool) -> Void) throws {
  let g = try Engine(u), s = g.scene; defer { g.stop() }; let q = s.setSurvey(); print("sets", q.sets, "ids that fit", q.fit, "of", q.ids, ", names that fit", q.named, "of", q.variants); check("ids of variant properties", q.fit * 100 >= q.ids * 95)
  var most: (n: Int, page: Int, main: Int) = (0, 0, 0); for k in s.pages.indices { try autoreleasepool { let p = try s.page(k); var n: [Int: Int] = [:]; for c in p.children { for i in s.everything(in: c.index) where s.kind(i) == "INSTANCE" { if let m = s.fileMain(i) { n[m, default: 0] += 1 } } }; if let b = n.max(by: { $0.value < $1.value }), b.value > most.n { most = (b.value, k, b.key) } } }
  let p = try s.page(most.page); s.shown = p; s.held = { _ in false }; func all(_ n: Node) -> Int { n.children.reduce(1) { $0 + all($1) } }; var t = Date(); let made = all(p); print("page \(most.page): \(made) layers, \(most.n) copies of one component placed on it, built in \(Int(Date().timeIntervalSince(t) * 1000)) ms")
  if let home = s.climb(most.main)?.page { let hp = home == most.page ? p : try s.page(home); func find(_ n: Node) -> Node? { if n.index == most.main { return n }; for c in n.children where s.everything(in: c.index).contains(most.main) { if let f = find(c) { return f } }; return nil }
    if let main = find(hp) { for turn in 0..<6 { if turn == 3 { s.near = { CGRect(x: 0, y: 0, width: 3000, height: 2000) }; print("copies in view first:") }; t = Date(); let x = try s.change([(main, [.opacity(0.35 + CGFloat(turn) / 10)])]); let a = Date().timeIntervalSince(t) * 1000; t = Date(); let l = s.renewed.count; s.renewed = []; _ = s.revert(x, g.archive); print(String(format: "a change to it: %.1f ms, %d areas drawn again, undone %.1f ms", a, l, Date().timeIntervalSince(t) * 1000)); s.catchUp(); s.renewed = []; if turn == 5 { s.near = nil; check("copies are as they were", !s.doc.hasChanges) } else { _ = all(p) } } } }
  var done = 0; for f in p.children where f.p.type == "FRAME" && !s.holdsMain(f.index) && done < 3 { t = Date(); let (x, _) = try s.makeComponent([f]); print(String(format: "a component from %d layers: %.1f ms", s.everything(in: f.index).count, Date().timeIntervalSince(t) * 1000)); if done == 0 { try s.export(from: g.archive, to: out); let e = try Engine(out); check("one record differs", e.scene.recordsDiffering(from: s.doc) == 1); e.stop() }; _ = s.revert(x, g.archive); check("back to a frame", f.p.type == "FRAME" && s.kind(f.index) == "FRAME" && !s.doc.hasChanges); done += 1 }
}
