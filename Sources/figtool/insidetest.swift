import Foundation
import CoreGraphics
import FigCodec

/// figtool folder insidetest : auto layout from loose layers, on designs made here. Every change is undone, done again, saved and opened again.
func insideTest(_ dir: URL) throws -> Bool {
  var ok = 0, bad = 0; func check(_ w: String, _ b: Bool, _ more: @autoclosure () -> String = "") { if b { ok += 1 } else { bad += 1; print("FAIL", w, more()) } }
  let fm = FileManager.default; try fm.createDirectory(at: dir, withIntermediateDirectories: true); let u = dir.appendingPathComponent("inside.fig"), v = dir.appendingPathComponent("inside-out.fig"); defer { try? fm.removeItem(at: u); try? fm.removeItem(at: v) }
  try Blank.write(to: u); let g = try Engine(u), s = g.scene, p = try s.page(0); defer { g.stop() }; s.shown = p; var y: CGFloat = 0
  func boxes(_ l: [(CGFloat, CGFloat, CGFloat, CGFloat)]) throws -> [Node] { y += 1000; return try l.enumerated().map { k, r in try s.create("ROUNDED_RECTANGLE", name: "Box \(k)", in: p, frame: CGRect(x: r.0, y: y + r.1, width: r.2, height: r.3)) } }
  func close(_ a: CGFloat?, _ b: CGFloat) -> Bool { abs((a ?? -1e9) - b) < 0.01 }
  /// Lines up these boxes and tells direction and gap.
  func guess(_ w: String, _ l: [(CGFloat, CGFloat, CGFloat, CGFloat)], _ way: Int, _ gap: CGFloat) throws {
    let n = try boxes(l), was = s.doc.edits, (x, f) = try s.autoLayout(n); check(w, f.p.stack == way && close(f.p.gap, gap), "way \(f.p.stack ?? 0), gap \(f.p.gap ?? 0)"); check(w + ": no room around several layers", f.pads == [0, 0, 0, 0])
    let back = s.revert(x, g.archive); check(w + ": undone", s.doc.edits.filter { !$0.value.isEmpty } == was.filter { !$0.value.isEmpty }); _ = s.revert(back, g.archive); check(w + ": done again", f.p.stack == way && f.children.count == l.count) }
  try guess("side by side", [(0, 0, 50, 50), (70, 0, 50, 50), (140, 0, 50, 50)], 1, 20)
  try guess("one below the other", [(0, 0, 50, 50), (0, 62, 80, 50), (0, 124, 20, 50)], 2, 12)
  try guess("two on top of each other and one beside", [(0, 0, 100, 100), (10, 10, 100, 100), (130, 0, 100, 100)], 1, 20)
  try guess("two on top of each other and one below", [(0, 0, 100, 100), (10, 10, 100, 100), (0, 130, 100, 100)], 2, 20)
  try guess("all in one place, spread out across", [(0, 0, 40, 40), (30, 0, 40, 40), (60, 2, 40, 40)], 1, 10)
  try guess("touching", [(0, 0, 40, 40), (40, 0, 40, 40)], 1, 0)
  // One layer: room on every side, and it stays where it is.
  var m = TextModel(); m.base.size = 14; m.autoSize = 1; m.replace(0..<0, with: "Send", style: 0); y += 1000; let t = try s.createText(m, in: p, at: CGPoint(x: 300, y: y)), z = t.p.size ?? .zero, at = t.pageFrame.origin
  let (x, f) = try s.autoLayout([t]); check("a text gets 10 on every side", f.pads == [10, 10, 10, 10], "\(f.pads)"); check("the frame is that much larger", close(f.p.size?.width, z.width + 20) && close(f.p.size?.height, z.height + 20), "\(f.p.size ?? .zero) around \(z)")
  check("the text stays where it was", close(t.pageFrame.minX, at.x) && close(t.pageFrame.minY, at.y), "\(t.pageFrame.origin) was \(at)"); check("the frame is in order", s.arranges(f)); let b = s.revert(x, g.archive); check("undone", t.parent === p && t.pageFrame.origin == at); _ = s.revert(b, g.archive)
  let (_, f2) = try s.autoLayout([f]); check("around a frame that has it already, a second one", f2 !== f && f2.children.first === f && f2.pads == [10, 10, 10, 10])
  func tell(_ n: Node) -> String { "\(n.p.type ?? "") \(n.p.name ?? "") \(n.p.stack ?? 0) \(n.p.gap ?? 0) \(n.pads) \(n.p.size ?? .zero) \(n.p.transform?.tx ?? 0),\(n.p.transform?.ty ?? 0)\n" + n.children.map(tell).joined() }
  try s.export(from: g.archive, to: v); let e = try Engine(v); defer { e.stop() }; let a = tell(p), c = tell(try e.scene.page(0)); check("the same after saving and opening", a == c, a + "---\n" + c)
  try insideParts(dir, check)
  try setsAway(dir, check)
  try ownLook(dir, check)
  print(bad == 0 ? "PASS" : "FAIL", "checks passed:", ok, "failed:", bad); return bad == 0
}

/// Components, properties, variants and text, on a design made here.
func insideParts(_ dir: URL, _ tell: (String, Bool, @autoclosure () -> String) -> Void) throws {
  let fm = FileManager.default, u = dir.appendingPathComponent("parts.fig"), v = dir.appendingPathComponent("parts-out.fig"); defer { try? fm.removeItem(at: u); try? fm.removeItem(at: v) }
  try Blank.write(to: u); let g = try Engine(u), s = g.scene, p = try s.page(0); defer { g.stop() }; s.shown = p; var steps: [Step] = []
  func check(_ w: String, _ b: Bool, _ more: String = "") { tell(w, b, more) }
  func look(_ e: Engine, _ n: Node) -> String { let z = n.p.size ?? .zero, t = n.p.transform ?? .identity
    return "\(n.p.type ?? "") \(n.p.name ?? "") \(n.p.text ?? "") \(n.p.visible != false) \(Int(t.tx.rounded())),\(Int(t.ty.rounded())) \(Int(z.width.rounded()))x\(Int(z.height.rounded())) \(n.p.fills?.first?.color ?? []) \(e.scene.mainProperties(n).map(\.name)) \(e.scene.variantGrid(n).map { "\($0.name)\($0.values)" })\n" + n.children.map { look(e, $0) }.joined() }
  func kept<T>(_ r: (Step, T)) -> T { steps.append(r.0); return r.1 }
  func fresh() throws -> String { try look(g, s.page(0)) }
  @discardableResult func did(_ w: String, _ x: Step) throws -> Step { steps.append(x); let a = look(g, p), b = try fresh(); check(w + ": shown as written", a == b, a + "---\n" + b); return x }
  func made(_ f: () throws -> Node) throws -> Node { var n: Node!; steps.append(try s.recorded { n = try f() }); return n }
  func box(_ n: String, _ q: Node, _ x: CGFloat, _ y: CGFloat, _ w: CGFloat = 40, _ h: CGFloat = 40) throws -> Node { try made { try s.create("ROUNDED_RECTANGLE", name: n, in: q, frame: CGRect(x: x, y: y, width: w, height: h)) } }
  func text(_ t: String, _ q: Node, _ x: CGFloat, _ y: CGFloat) throws -> Node { var m = TextModel(); m.base.size = 14; m.autoSize = 1; m.replace(0..<0, with: t, style: 0); return try made { try s.createText(m, in: q, at: CGPoint(x: x, y: y)) } }
  func deep(_ n: Node, _ f: (Node) -> Bool) -> Node? { for k in n.children { if f(k) { return k }; if let x = deep(k, f) { return x } }; return nil }
  func wide(_ n: Node) -> CGFloat { n.p.size?.width ?? -1 }

  // A button that is as wide as its words, in a card that is as wide as the button.
  let label = try text("OK", p, 0, 0), inner = try kept(s.autoLayout([label])), button = try kept(s.makeComponent([inner])); let words = try kept(s.makeProperty(label, .text, name: "Label"))
  let first = try kept(s.placeCopy(of: button.index, in: p, at: CGPoint(x: 400, y: 100))), frame = try kept(s.autoLayout([first])), card = try kept(s.makeComponent([frame])), one = try kept(s.placeCopy(of: card.index, in: p, at: CGPoint(x: 400, y: 400))), two = try kept(s.placeCopy(of: card.index, in: p, at: CGPoint(x: 400, y: 600)))
  check("a copy inside a copy", one.children.first?.p.type == "INSTANCE" && one.children.first?.children.first?.p.text == "OK")
  check("nothing shown outside yet", s.exposed(one).isEmpty && s.exposure(first) == false && s.exposure(one) == nil); try did("showing properties outside", s.expose(first, true)); check("now they are", s.exposed(one).count == 1 && s.exposed(one).first.map { s.properties($0).map(\.name) } == ["Label"])
  let before = wide(one), was = wide(one.children[0]); try did("words set from outside", s.setProperty(s.exposed(one)[0], words, .text("A much longer label"))); check("the words are there", deep(one) { $0.p.type == "TEXT" }?.p.text == "A much longer label"); check("the inner copy grew", wide(one.children[0]) > was + 20, "\(wide(one.children[0])) from \(was)")
  check("the outer copy grew as much", abs((wide(one) - before) - (wide(one.children[0]) - was)) < 0.01, "outer \(before) to \(wide(one)), inner \(was) to \(wide(one.children[0]))"); check("the other copy did not", wide(two) == before)
  do { let q = try kept(s.placeCopy(of: button.index, in: p, at: CGPoint(x: 2000, y: 100))), plain = try made { try s.create("FRAME", name: "Plain", in: p, frame: CGRect(x: 1900, y: 0, width: 300, height: 200)) }; steps.append(try s.move([q], into: plain, at: 0)); let main = try kept(s.makeComponent([plain])), z = try kept(s.placeCopy(of: main.index, in: p, at: CGPoint(x: 2000, y: 600))), t = deep(z) { $0.p.type == "TEXT" }!, w = wide(z.children[0])
    try did("words typed inside a copy in a copy", s.changeText(t) { s in var m = try s.textModel(t); m.replace(0..<m.chars.count, with: "Typed right into it", style: 0); try s.write(t, m) }); check("the part grew", wide(z.children[0]) > w + 20, "\(wide(z.children[0])) from \(w)"); check("the card is as large as before", z.p.size == main.p.size) }
  try did("no longer shown", s.expose(first, false)); check("gone outside", s.exposed(one).isEmpty)

  // Order
  let second = try kept(s.addProperty(button, "Second", .bool(true))), third = try kept(s.addProperty(button, "Third", .bool(true))); func order() -> [String] { s.mainProperties(button).map(\.name) }; check("in the order they were made", order() == ["Label", "Second", "Third"], "\(order())")
  try did("a property up", s.moveProperty(button, third, by: -1)); check("its place", order() == ["Label", "Third", "Second"], "\(order())"); try did("a property down", s.moveProperty(button, words, by: 1)); check("its place too", order() == ["Third", "Label", "Second"], "\(order())"); check("copies follow", s.properties(first).map(\.name) == order()); check("no further than the end", try s.moveProperty(button, second, by: 1).isEmpty)

  // Notes
  try did("a note", s.describe(button, note: "For the main action.\nOne per screen.")); try did("a link", s.describe(button, link: "https://example.com/button")); check("both are kept", s.about(button).map { $0.note == "For the main action.\nOne per screen." && $0.link == "https://example.com/button" } == true)

  // Pushing changes to the main component
  try did("a colour in one copy", s.change([(two, [.fill([1, 0, 0])])])); try did("words in it", s.setProperty(two.children[0], words, .text("Go"))); let left = s.differences(two).count
  let old = card.p.fills?.first?.color; try did("pushed", s.push(two)); check("the component has it", card.p.fills?.first?.color.first == 1, "\(card.p.fills?.first?.color ?? []) was \(old ?? [])"); check("the other copy too", one.p.fills?.first?.color.first == 1); check("its words stay in that copy, they belong to the button", deep(two) { $0.p.type == "TEXT" }?.p.text == "Go" && label.p.text == "OK"); check("less differs than before", s.differences(two).count < left, "\(s.differences(two).map(\.what))")

  // Sets
  let a = try box("On", p, 900, 0), b = try box("Off", p, 1000, 0), c = try box("Maybe", p, 1100, 0); let (x, set) = try s.makeSet([a, b, c]); steps.append(try s.change(set.children.map { ($0.children[0], [.rename("Shape")]) })); try did("a set from plain layers", x)
  check("three variants", s.isVariantSet(set) && set.children.count == 3 && set.children.allSatisfy { $0.p.type == "SYMBOL" }, look(g, set)); let axis = s.variantGrid(set)[0]; check("with their names as values", axis.values == ["On", "Off", "Maybe"], "\(axis.values)")
  try did("a value further up", s.moveValue(set, axis.name, "Maybe", by: -1)); check("in that order", s.variantGrid(set)[0].values == ["On", "Maybe", "Off"]); let state = try kept(s.placeCopy(of: set.index, in: p, at: CGPoint(x: 900, y: 300))); check("copies offer the same order", s.variantAxes(state).first?.values == ["On", "Maybe", "Off"])
  try did("a second property", s.addAxis(set, "Size")); try did("moved to the front", s.moveAxis(set, "Size", by: -1)); check("it is first", s.variantGrid(set).map(\.name) == ["Size", axis.name]); check("no variants are the same", s.conflicts(set).isEmpty)
  let l = s.matching([set.children[0].children[0]]); check("the same layer in every variant", l.count == 3 && Set(l.compactMap { $0.parent?.index }).count == 3, "\(l.count)"); try did("a colour for all of them", s.change(l.map { ($0, [.fill([0, 0, 1])]) })); check("all have it", set.children.allSatisfy { $0.children[0].p.fills?.first?.color[2] == 1 })
  // Two that say the same, as another program can leave them.
  steps.append(try s.change([(set.children[1], [.rename(set.children[0].p.name ?? "")])])); check("two that say the same are found", s.conflicts(set).count == 2); try did("one gets another value", s.setValue(set.children[1], axis.name, "Later")); check("and all is well", s.conflicts(set).isEmpty)

  // Uses
  var n = s.componentUses(); check("copies are counted", s.copies(of: button.index, n) == 2 && s.copies(of: card.index, n) == 2 && s.copies(of: set.index, n) == 1, "\(s.copies(of: button.index, n)) \(s.copies(of: card.index, n)) \(s.copies(of: set.index, n))"); let spare = try kept(s.makeComponent([box("Spare", p, 1500, 0)])); n = s.componentUses(); check("one that nobody uses", s.isUnused(spare.index, n) && !s.isUnused(card.index, n))
  let r = try s.replaceUses(of: card.index, with: spare.index); steps.append(r.step); check("every copy shows the other one", r.done == 2 && r.left == 0 && s.component(of: one) == spare.index && s.component(of: two) == spare.index, "\(r.done) \(r.left)"); check("shown as written after replacing", try look(g, p) == fresh())

  // Text
  let t = try text("One\nTwo\nThree", p, 0, 900), high = t.p.size?.height ?? 0; func say(_ q: TextChange) throws -> Step { try s.changeText(t) { s in var m = try s.textModel(t); try s.restyle(&m, nil, q); try s.write(t, m) } }
  try did("room between paragraphs", say(.paragraphGap(10))); check("twice ten higher", abs((t.p.size?.height ?? 0) - high - 20) < 0.01, "\(t.p.size?.height ?? 0) from \(high)"); try did("an indent", say(.firstLine(24))); let m = try s.textModel(t); check("both can be read back", m.paragraphGap == 10 && m.indent == 24)
  try did("a list", say(.list(2))); try did("room between its items", say(.listGap(4))); check("the items are closer", abs((t.p.size?.height ?? 0) - high - 8) < 0.01, "\(t.p.size?.height ?? 0) from \(high)")
  if let f = Fonts.families.first(where: { f in Fonts.styles(f).first.map { q in var z = TextStyle(); z.family = f; z.style = q.name; return !Fonts.axes(z).isEmpty } ?? false }) {
    try did("a font that can be varied", say(.font(f, nil))); let z = try s.textModel(t).looks(nil)[0], ax = Fonts.axes(z)[0]; try did("another \(ax.name)", say(.axis(ax.tag, ax.high))); let q = Fonts.axes(try s.textModel(t).looks(nil)[0]).first { $0.tag == ax.tag }; check("the axis is set", q?.now == ax.high, "\(q?.now ?? -1) of \(ax.high)")
    try did("beyond its end", say(.axis(ax.tag, ax.high + 500))); check("stays at the end", Fonts.axes(try s.textModel(t).looks(nil)[0]).first { $0.tag == ax.tag }?.now == ax.high) } else { print("no variable font here, so axes are not checked") }
  try did("two sizes", s.changeText(t) { s in var m = try s.textModel(t); try s.restyle(&m, 0..<3, .size(20)); try s.write(t, m) }); try did("each a little larger", s.nudge([t]) { .size($0.size + 1) }); check("each by one", Set(try s.textModel(t).looks(nil).map(\.size)) == [21, 15], "\(try s.textModel(t).looks(nil).map(\.size))")

  // Styles
  let red = try box("Red", p, 1700, 0), blue = try box("Blue", p, 1750, 0); steps.append(try s.change([(red, [.fill([1, 0, 0])]), (blue, [.fill([0, 0, 1])])]))
  let (s1, st1) = try s.newStyle("Set/Red", from: red, .fill); steps.append(s1); let (s2, st2) = try s.newStyle("Set/Blue", from: blue, .fill); steps.append(s2); func names() -> [String] { s.sharedStyles(.fill).map(\.title) }; func style(_ n: String) -> SharedStyle { s.sharedStyles(.fill).first { $0.title == n }! }
  check("two styles", names() == ["Red", "Blue"], "\(names())"); try did("a style up", s.moveStyle(st2, by: -1)); check("it is first", names() == ["Blue", "Red"], "\(names())"); try did("a style down", s.moveStyle(style("Blue"), by: 1)); check("it is last", names() == ["Red", "Blue"], "\(names())")
  check("the library lists them in that order", s.library().colors.map(\.name) == ["Set/Red", "Set/Blue"], "\(s.library().colors.map(\.name))")
  try did("what a style is for", s.change(style("Red"), .note("Only for errors"))); check("the words are kept", style("Red").note == "Only for errors")
  let worn = try kept(s.placeCopy(of: spare.index, in: p, at: CGPoint(x: 1700, y: 300))); try did("a style in a copy", s.wear([worn.children.first ?? worn], .fill, st1)); let used = s.styleUses(of: [st1, st2]); check("uses are counted", used.count(st1) == 2 && used.count(st2) == 1, "\(used.count(st1)) \(used.count(st2))")
  let swap = try s.replaceStyle(st1, with: st2); steps.append(swap.step); s.finishStyles(); check("another style everywhere", swap.count == 2 && red.p.fills?.first?.color.prefix(3).elementsEqual([0, 0, 1]) == true, "\(swap.count) \(red.p.fills?.first?.color ?? [])"); let u2 = s.styleUses(of: [st1, st2]); check("the old one is unused", u2.count(st1) == 0 && u2.count(st2) == 3, "\(u2.count(st1)) \(u2.count(st2))"); check("shown as written after that", try look(g, p) == fresh())

  // Everything back, everything again, and through a file
  let end = look(g, p); var back: [Step] = []; for k in steps.reversed() { back.append(s.revert(k, g.archive)) }; do { let a = look(g, p), b = try fresh(); check("undone, shown as written", a == b, a + "---\n" + b) }; for k in back.reversed() { _ = s.revert(k, g.archive) }; check("done again", look(g, p) == end, look(g, p) + "---\n" + end)
  try s.export(from: g.archive, to: v); let e = try Engine(v); defer { e.stop() }; let z = look(e, try e.scene.page(0)); check("the same after saving and opening", z == end, z + "---\n" + end)
}

/// What a copy says about its own stroke and effects has to be there when the file is opened again.
private func ownLook(_ dir: URL, _ tell: (String, Bool, @autoclosure () -> String) -> Void) throws {
  let u = dir.appendingPathComponent("look.fig"), v = dir.appendingPathComponent("look-two.fig"); defer { for x in [u, v] { try? FileManager.default.removeItem(at: x) } }
  try Blank.write(to: u); let g = try Engine(u), s = g.scene, p = try s.page(0); defer { g.stop() }; s.shown = p; var f: Node!; _ = try s.recorded { f = try s.create("FRAME", name: "Card", in: p, frame: CGRect(x: 0, y: 0, width: 100, height: 60)); _ = try s.create("ELLIPSE", name: "Dot", in: f, frame: CGRect(x: 10, y: 10, width: 20, height: 20)) }
  _ = try s.change([(f, [.paint(.strokes, .add), .strokeWeight(4), .look(.dash([6, 2])), .effect(.add(1)), .shape(.rough(.widths(Rough.shapes[1].stops)))])]); _ = try s.newStyle("Paper", from: f, .fill); let main = try s.makeComponent([f]).1
  func look(_ n: Node, _ at: Scene) -> String { let q = n.p; return "fill style \({ if case .one = at.styleUses(n)[.fill] { return true }; return false }()) fills \(q.fills?.count ?? 0) strokes \(q.strokes?.count ?? 0) weight \(q.strokeWeight ?? 1) dash \(q.dash ?? []) cap \(q.strokeCap ?? 0) join \(q.strokeJoin ?? 0) miter \(String(format: "%.2f", q.miter ?? 4)) effects \(q.effects?.count ?? 0) brush \(q.rough?.counts == true) \((q.rough?.stops ?? []).map { String(format: "%.2f", $0.up) }) side \(q.strokeSide ?? 1)" }
  let list: [(String, (Node) throws -> Step)] = [("cap", { try s.change([($0, [.shape(.dashCap(1))])]) }), ("join", { try s.change([($0, [.shape(.join(2))])]) }), ("miter", { try s.change([($0, [.shape(.miter(1.2))])]) }), ("solid", { try s.change([($0, [.look(.dash([]))])]) }), ("no effects", { try s.change([($0, [.effect(.clear)])]) }), ("no fill style", { try s.leave([$0], .fill) }), ("no fill", { try s.change([($0, [.paint(.fills, .remove(0))])]) }), ("no stroke", { try s.change([($0, [.paint(.strokes, .remove(0))])]) }), ("even width", { try s.change([($0, [.shape(.rough(.widths(nil)))])]) }), ("another width", { try s.change([($0, [.shape(.rough(.widths(Rough.shapes[2].stops)))])]) }), ("outlined", { try s.outlineStroke([$0]).0 })]
  for k in [1, 1.5] as [CGFloat] { for (name, f) in list { var n = try s.placeCopy(of: main.index, in: p, at: CGPoint(x: 400, y: 100)).1; if k != 1 { n = try s.scale([n], by: k, about: .zero).1[0] }; let was = look(n, s); let st: Step; do { st = try f(n) } catch { tell("own \(name): \(error)", error is Refusal, ""); _ = try s.delete([n]); continue }; let now = look(n, s); try s.export(from: g.archive, to: v); let e = try Engine(v), q = try e.scene.page(0); defer { e.stop() }
    let o = q.children.first { $0.p.type == "INSTANCE" }; tell("own \(name), \(k == 1 ? "" : "scaled, ")opened again", o.map { look($0, e.scene) } == now && now != was, "\(o.map { look($0, e.scene) } ?? "gone") not \(now), before \(was)"); if name != "outlined", !s.differences(n).isEmpty { tell("\(name) is listed as a change", s.differences(n).contains { ["Fill", "Stroke", "Effects"].contains($0.what) }, "\(s.differences(n).map(\.what))"); let back = try s.reset(n, s.differences(n).filter { ["Fill", "Stroke", "Effects"].contains($0.what) }); tell("\(name), and back to the component's", look(n, s) == was, "\(look(n, s)) not \(was)"); _ = s.revert(back, g.archive) }; tell("own \(name) differs from the component", !s.differences(n).isEmpty || name == "outlined", ""); _ = s.revert(st, g.archive); tell("\(name), undone", look(n, s) == was, look(n, s)); _ = try s.delete([n]) } }
}

/// A component, and a set of variants, copied to another file: each comes as a copy of itself, with the component behind it.
private func setsAway(_ dir: URL, _ tell: (String, Bool, @autoclosure () -> String) -> Void) throws {
  let u = dir.appendingPathComponent("sets.fig"), v = dir.appendingPathComponent("sets-two.fig"), w = dir.appendingPathComponent("sets-out.fig"); defer { for x in [u, v, w] { try? FileManager.default.removeItem(at: x) } }
  func label(_ n: Node) -> Node? { n.isWords ? n : n.children.lazy.compactMap(label).first }
  try Blank.write(to: u); let g = try Engine(u), s = g.scene, p = try s.page(0); defer { g.stop() }; s.shown = p
  func part(_ name: String, _ y: CGFloat) throws -> (Node, GUID) { var m = TextModel(); m.base.size = 14; m.autoSize = 1; m.replace(0..<0, with: "Send", style: 0); let t = try s.createText(m, in: p, at: CGPoint(x: 0, y: y)), f = try s.autoLayout([t]).1, c = try s.makeComponent([f]).1; _ = try s.change([(c, [.rename(name)])]); return (c, try s.makeProperty(t, .text, name: "Label").1) }
  let (one, a) = try part("One", 0), (two, b) = try part("Two", 200); let x = try s.placeCopy(of: one.index, in: p, at: CGPoint(x: 300, y: 0)).1, y = try s.placeCopy(of: two.index, in: p, at: CGPoint(x: 300, y: 200)).1; _ = try s.setProperty(x, a, .text("Mine")); _ = try s.setProperty(y, b, .text("Yours")); _ = try s.addVariant(two)
  for (name, l) in [("a component", [one]), ("a component and a copy", [one, x]), ("a set", [two.parent!]), ("a set and a copy", [two.parent!, y])] {
    try Blank.write(to: v); let e = try Engine(v), o = e.scene, q = try o.page(0); defer { e.stop() }; o.shown = q; let made = try o.paste(s.parcel(s.copied(l), g.archive), into: q, above: nil, e.archive) { $0 }.1
    func told(_ s: Scene, _ l: [Node]) -> [String] { l.map { "\($0.p.type ?? "") \(label($0)?.p.text ?? "none") \(s.properties($0).count) \(s.component(of: $0) != nil)" } }
    // Once more, and as Figma's clipboard would have it: the component still has its set, and its text still follows the property.
    let one = o.mainForTests(made[0]); tell(name + ": an id of its own", made.allSatisfy { k in o.component(of: k).map { o.guidForTests($0) != k.p.guid } ?? false }, "")
    for (how, c) in [("again", try o.parcel(o.copied(made), e.archive)), ("through the clipboard", try FigmaClip(FigmaClip.html(s.parcel(s.copied(l), g.archive))).parcel)] { let v2 = dir.appendingPathComponent("sets-three.fig"); try Blank.write(to: v2); let e2 = try Engine(v2), o2 = e2.scene, q2 = try o2.page(0); defer { e2.stop(); try? FileManager.default.removeItem(at: v2) }; o2.shown = q2
      let m2 = try o2.paste(c, into: q2, above: nil, e2.archive) { $0 }.1; tell(name + ", " + how, told(o2, m2) == told(o, made) && o2.mainForTests(m2[0]) == one, "\(told(o2, m2)) \(o2.mainForTests(m2[0])) not \(one)") }
    let want = [name.hasPrefix("a set") || name.hasPrefix("a component") ? "INSTANCE Send 1 true" : ""] + (l.count > 1 ? ["INSTANCE \(name.hasPrefix("a set") ? "Yours" : "Mine") 1 true"] : []); tell(name + ", in another file", told(o, made) == want, "\(told(o, made)) not \(want)")
    tell(name + ": its words can change", (try? o.setProperty(made[0], o.properties(made[0]).first { $0.name == "Label" }?.id ?? 0, .text("New"))) != nil && label(made[0])?.p.text == "New", label(made[0])?.p.text ?? "none")
    try o.export(from: e.archive, to: w); let z = try Engine(w), r = try z.scene.page(0); defer { z.stop() }; tell(name + ", saved and opened", r.children.count == made.count && told(z.scene, r.children)[0].hasPrefix("INSTANCE New") && Set(r.children.map(\.index)).count == made.count, "\(told(z.scene, r.children))") }
}
