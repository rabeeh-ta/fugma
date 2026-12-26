import Foundation
import CoreGraphics
import FigCodec

/// figtool folder partsmany [words]: several instances at once, of one component, of one set and of different ones, on the page, scaled and in instances.
func partsMany(_ dir: URL, _ only: [String]) throws -> Bool {
  let b = try PartsBench("partsmany", dir), k = b.k, s = b.s, p = b.p; func wanted(_ w: String) -> Bool { only.allSatisfy { w.contains($0) } }
  func copy(_ i: Int, _ x: CGFloat, _ y: CGFloat, in q: Node? = nil) throws -> Node { try s.placeCopy(of: i, in: q ?? p, at: CGPoint(x: x, y: y)).1 }
  func icon(_ name: String, _ y: Int, _ c: [CGFloat]) throws -> Node { let f = try k.make("FRAME", name, (0, y, 20, 20)), r = try k.make("ELLIPSE", "Ring", (2, 2, 16, 16), in: f); _ = try s.change([(r, [.fill(c)])]); return try s.makeComponent([f]).1 }
  let sun = try icon("Sun", 0, [1, 0, 0]), moon = try icon("Moon", 40, [0, 0, 1])
  /// A component with words, an icon that can be hidden and changed, and with these sizes as its variants.
  func part(_ name: String, _ y: Int, _ sizes: [String], words: String) throws -> [Node] {
    let f = try k.make("FRAME", name, (0, y, 160, 40)), label = try k.words(words, "Label", in: f), pic = try s.placeCopy(of: sun.index, in: f, at: CGPoint(x: 120, y: CGFloat(y) + 20)).1; _ = try s.change([(pic, [.rename("Icon")])]); _ = try s.change([(f, [.flow(.direction(1)), .fill([0.8, 0.8, 0.8])])])
    let one = try s.makeComponent([f]).1; _ = try s.makeProperty(label, .text, name: "Words"); _ = try s.makeProperty(pic, .visible, name: "Icon"); _ = try s.makeProperty(pic, .component, name: "Which"); guard sizes.count > 1 else { return [one] }
    var all = [one]; for _ in sizes.dropFirst() { all.append(try s.addVariant(one).1) }; let set = one.parent!; _ = try s.renameVariant(set, name); _ = try s.renameAxis(set, "Property 1", to: "Size"); for (v, z) in Swift.zip(all, sizes) { _ = try s.setValue(v, "Size", z) }
    for (n, v) in all.enumerated() { _ = try s.change([(v, [.radius(CGFloat(n * 5))])]) }; return all }
  let button = try part("Button", 100, ["Small", "Medium", "Large"], words: "Go"), chip = try part("Chip", 500, ["Large", "Small"], words: "Tag"), plain = try part("Plain", 800, [""], words: "Plain")
  let card = try k.make("FRAME", "Card", (0, 1000, 300, 120)); _ = try copy(button[0].index, 90, 1030, in: card); let second = try copy(button[0].index, 90, 1090, in: card); _ = try s.change([(second, [.rename("Second")])]); let cardMain = try s.makeComponent([card]).1; _ = try s.expose(cardMain.children[0], true)
  let a = try copy(button[0].index, 700, 100), c = try copy(button[2].index, 700, 200), d = try copy(chip[1].index, 700, 300), e = try copy(plain[0].index, 700, 400), o = try copy(cardMain.index, 800, 600), o2 = try copy(cardMain.index, 1200, 600), big = try s.scale([try copy(button[1].index, 1100, 100)], by: 2, about: .zero).1[0]
  func inner(_ q: Node, _ n: String) -> Node { b.kid(q, n) }; func at(_ n: Node, _ name: String) -> Scene.Value? { s.properties(n).first { $0.name == name }?.value }; func size(_ n: Node) -> String { s.variantAxes(n).first { $0.name == "Size" }?.now ?? "-" }
  func told(_ l: [Node]) -> String { let q = s.shared(l); return (q.axes.map { "\($0.name) \(q.mixedAxes.contains($0.name) ? "Mixed" : $0.now) of \($0.values.joined(separator: "/"))" } + q.properties.map { x in x.name + (q.mixed.contains(x.id) ? " Mixed" : "") }).joined(separator: ", ") }
  func prop(_ l: [Node], _ name: String) -> ComponentProperty { s.shared(l).properties.first { $0.name == name }! }
  _ = b.tell(); b.settle(); k.check("made here: written as in real files", b.known.isEmpty, "\(b.known)")

  // What they have in common
  k.check("one alone", told([a]) == "Size Small of Small/Medium/Large, Words, Icon, Which", told([a])); k.check("two of one set", told([a, c]) == "Size Mixed of Small/Medium/Large, Words, Icon, Which", told([a, c]))
  k.check("of two sets", told([a, d]) == "Size Small of Small/Large, Words Mixed, Icon, Which", told([a, d])); k.check("one has no variants", told([a, d, e]) == "Words Mixed, Icon, Which", told([a, d, e])); k.check("nothing in common", told([a, o]) == "", told([a, o]))
  k.check("not with another layer", s.shared([a, card]).isEmpty && s.shared([]).isEmpty); k.check("inside them", s.sharedInside([o, o2]).map(\.name) == ["Button"] && s.sharedInside([o, a]).isEmpty, "\(s.sharedInside([o, o2]).map(\.name))")
  func did(_ w: String, _ f: () throws -> Step, _ want: () -> [(String, String)]) throws { guard wanted(w) else { return }; let n = b.refused.count; try b.one(w, keep: true, f); guard b.refused.count == n else { k.check(w + ": done", false, b.refused.last!); return }; for (x, y) in want() { k.check(w, x == y, "\(x), should be \(y)") }; _ = s.revert(b.last!, b.g.archive); _ = b.tell() }
  // One change for all of them, one step
  try did("one size for all", { try s.turn([a, c, big], "Size", "Medium") }) { [([a, c, big].map(size).joined(separator: " "), "Medium Medium Medium"), ("\([a, c, big].map { $0.p.radii?.first ?? 0 })", "[5.0, 5.0, 10.0]")] }
  try did("one size, in two sets", { try s.turn([a, d, c], "Size", "Large") }) { [([a, d, c].map(size).joined(separator: " "), "Large Large Large"), ([a, d].map { s.component(of: $0).map(s.componentName) ?? "" }.joined(separator: " "), "Button Chip")] }
  try did("one text for all", { try s.setShared([a, d, e, big], prop([a, d, e, big], "Words"), .text("All")) }) { [([a, d, e, big].map { b.kid($0, "Label").p.text ?? "" }.joined(separator: " "), "All All All All")] }
  try did("no icon anywhere", { try s.setShared([a, d, e], prop([a, d, e], "Icon"), .bool(false)) }) { [("\([a, d, e].map { b.kid($0, "Icon").p.visible != false })", "[false, false, false]")] }
  try did("another icon everywhere", { try s.setShared([a, d, e], prop([a, d, e], "Which"), .component(moon.index)) }) { [("\([a, d, e].map { s.component(of: b.kid($0, "Icon")) == moon.index })", "[true, true, true]")] }
  try did("two in one instance", { try s.turn([inner(o, "Button"), inner(o, "Second")], "Size", "Large") }) { [([inner(o, "Button"), inner(o, "Second")].map(size).joined(separator: " "), "Large Large")] }
  try did("words of two in one instance", { let l = [inner(o, "Button"), inner(o, "Second"), a]; return try s.setShared(l, prop(l, "Words"), .text("In")) }) { [([inner(o, "Button"), inner(o, "Second"), a].map { b.kid($0, "Label").p.text ?? "" }.joined(separator: " "), "In In In")] }
  try did("those that show outside", { let l = s.sharedInside([o, o2])[0].nodes; return try s.setShared(l, prop(l, "Words"), .text("Out")) }) { [([o, o2].map { b.kid($0, "Button", "Label").p.text ?? "" }.joined(separator: " "), "Out Out"), (b.kid(o, "Second", "Label").p.text ?? "", "Go")] }
  // Already so on one of them: that one keeps its bytes. And what one of them doesn't have is refused as a whole
  do { let was = b.j.bytes()[c.index]; let st = try s.turn([a, c], "Size", "Large"); k.check("one that has it already isn't touched", b.j.bytes()[c.index] == was && size(a) == "Large"); _ = s.revert(st, b.g.archive); _ = b.tell() }
  try b.one("a size that one doesn't have") { try s.turn([a, d], "Size", "Medium") }; k.check("refused as a whole", b.refused.last?.contains("No variant has Size") == true && size(a) == "Small", "\(b.refused)")
  // Everything taken back from several at once: whole instances, and two layers of one instance
  do { let first = try s.recorded { _ = try s.setShared([a, d, e], prop([a, d, e], "Words"), .text("All")); _ = try s.change([(a, [.opacity(0.4)]), (b.kid(o, "Button"), [.opacity(0.3)]), (b.kid(o, "Second"), [.opacity(0.6)]), (o2, [.opacity(0.5)])]) }; _ = b.tell()
    func left(_ l: [Node]) -> String { l.map { "\(s.differences($0).count)" }.joined(separator: " ") }
    k.check("they differ before", !left([a, d, e, inner(o, "Button"), inner(o, "Second"), o2]).components(separatedBy: " ").contains("0"), left([a, d, e, inner(o, "Button"), inner(o, "Second"), o2]))
    try did("all taken back at once", { try s.reset([a, d, e, inner(o, "Button"), inner(o, "Second")]) }) { [(left([a, d, e, inner(o, "Button"), inner(o, "Second")]), "0 0 0 0 0"), ([a, d, e].map { b.kid($0, "Label").p.text ?? "" }.joined(separator: " "), "Go Tag Plain"), ("\([a.p.opacity ?? 1, inner(o, "Button").p.opacity ?? 1, inner(o, "Second").p.opacity ?? 1])", "[1.0, 1.0, 1.0]"), (left([o2]), "1")] }
    try did("an instance and a layer in it", { try s.reset([o, inner(o, "Button")]) }) { [(left([o]), "0")] }
    _ = s.revert(first, b.g.archive); _ = b.tell() }
  do { let l = [try copy(button[0].index, 1500, 100), try copy(button[0].index, 1500, 200)]; _ = b.tell(); try b.one("nothing to take back") { try s.reset(l) }; k.check("says so", b.refused.last?.contains("Nothing here differs") == true, "\(b.refused.last ?? "")") }
  // Layers of instances are copied as they look, and the instances stay as they are
  do { let first = try s.setShared([a], prop([a], "Words"), .text("Mine")); _ = b.tell(); let was = b.j.bytes(), label = b.kid(a, "Label"), deep = inner(o, "Button"), kids = a.children.map(ObjectIdentifier.init), frame = label.pageFrame, far = deep.pageFrame
    let c = try s.copied([label, deep]); k.check("copying changes nothing in the file", b.j.bytes() == was, b.j.apart(was, b.j.bytes())); k.check("the same layers are still there", a.children.map(ObjectIdentifier.init) == kids && label.parent != nil && label.p.text == "Mine")
    let (st, made) = try s.paste(c, into: p, above: nil) { $0 }; let t = made.first { $0.p.type == "TEXT" }, i = made.first { $0.p.type == "INSTANCE" }
    k.check("a text of its own with the words of the instance", t?.p.text == "Mine" && t?.insideInstance == false && t.map { abs($0.pageFrame.minX - frame.minX) < 0.01 && abs($0.pageFrame.minY - frame.minY) < 0.01 && $0.pageFrame.size == frame.size } == true, "\(String(describing: t?.p.text)) \(String(describing: t?.pageFrame)) \(frame)")
    k.check("an instance inside one stays an instance", i.map { s.component(of: $0) == button[0].index && abs($0.pageFrame.minX - far.minX) < 0.01 && $0.pageFrame.size == far.size } == true, "\(made.map { $0.p.type ?? "" })"); k.check("the bench finds nothing wrong", b.news(b.j).isEmpty, "\(b.news(b.j).prefix(3))")
    _ = s.revert(st, b.g.archive); _ = s.revert(first, b.g.archive); _ = b.tell() }
  return k.end()
}
