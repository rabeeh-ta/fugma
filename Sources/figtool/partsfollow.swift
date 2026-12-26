import Foundation
import CoreGraphics
import FigCodec

/// figtool folder partsfollow [words]: changes to main components, sets, variables and styles, and what instances with and without changes of their own make of them.
func partsFollow(_ dir: URL, _ only: [String]) throws -> Bool {
  let b = try PartsBench("partsfollow", dir), k = b.k, s = b.s, p = b.p, m = s.modes; func wanted(_ w: String) -> Bool { only.allSatisfy { w.contains($0) } }
  let set = try m.addSet("Theme", modes: ["Light", "Dark"]).1, light = m.modes(of: set)[0].id, dark = m.modes(of: set)[1].id
  let v = try m.add([.init("space", .number, [.number(10), .number(20)]), .init("half", .number, [.number(50), .number(25)]), .init("back", .color, [.color([1, 0, 0, 1]), .color([0, 0, 1, 1])]), .init("size", .text, [.text("Small"), .text("Large")])], to: set).1, (space, half, back) = (v[0], v[1], v[2])
  func color(_ n: Node) -> [CGFloat] { (n.p.fills?.first?.color ?? []).prefix(3).map { ($0 * 100).rounded() / 100 } }
  let icon = try k.make("FRAME", "Icon", (0, 0, 20, 20)); _ = try k.make("ELLIPSE", "Ring", (2, 2, 16, 16), in: icon); let iconMain = try s.makeComponent([icon]).1
  let star = try k.make("FRAME", "Star", (0, 40, 20, 20)); _ = try k.make("ROUNDED_RECTANGLE", "Ring", (4, 4, 12, 12), in: star); let starMain = try s.makeComponent([star]).1
  let card = try k.make("FRAME", "Card", (0, 100, 200, 120)); let box = try k.make("ROUNDED_RECTANGLE", "Box", (10, 10, 40, 40), in: card), label = try k.words("Label", "Label", in: card), row = try k.make("FRAME", "Row", (10, 60, 100, 30), in: card); _ = try k.make("ROUNDED_RECTANGLE", "R1", (0, 0, 20, 20), in: row); _ = try k.make("ELLIPSE", "R2", (30, 0, 20, 20), in: row)
  _ = try s.change([(row, [.flow(.direction(1))])]); _ = try s.placeCopy(of: iconMain.index, in: card, at: CGPoint(x: 150, y: 60))
  _ = try s.change([(card, [.flow(.direction(2)), .fill([1, 1, 1])])]); _ = try s.change([(card, [.flow(.gap(8)), .flow(.pads([12, 12, 12, 12])), .radius(8), .paint(.strokes, .add), .strokeWeight(2)])]); let main = try s.makeComponent([card]).1
  func copy(_ i: Int, _ name: String?, _ x: CGFloat, _ y: CGFloat, in q: Node? = nil) throws -> Node { let n = try s.placeCopy(of: i, in: q ?? p, at: CGPoint(x: x, y: y)).1; if let name { _ = try s.change([(n, [.rename(name)])]) }; return n }
  let holder = try k.make("FRAME", "Holder", (0, 400, 300, 200)); _ = try copy(main.index, nil, 150, 480, in: holder); let holderMain = try s.makeComponent([holder]).1
  let plain = try copy(main.index, nil, 600, 100), own = try copy(main.index, "Own", 1000, 100), outer = try copy(holderMain.index, nil, 600, 500), big0 = try copy(main.index, nil, 1000, 500), night = try k.make("FRAME", "Dim", (1400, 0, 400, 400)); _ = try m.choose(dark, for: set, on: [night]); let there = try copy(main.index, nil, 1600, 200, in: night)
  let big = try s.scale([big0], by: 2, about: CGPoint(x: 1000, y: 500)).1[0]
  _ = try s.change([(own, [.fill([0, 1, 0]), .radius(20), .flow(.gap(30)), .flow(.pads([1, 2, 3, 4])), .opacity(0.5)])]); _ = try s.change([(b.kid(own, "Box"), [.fill([0, 1, 1]), .radius(9)])]); _ = try k.say("Own words", b.kid(own, "Label")); _ = try s.change([(own, [.resize(CGSize(width: 300, height: own.p.size!.height))])])
  b.settle(); k.check("made here: written as in real files", b.known.isEmpty, "\n    " + b.known.map { "\($0.key): \($0.value.joined(separator: "; "))" }.sorted().prefix(12).joined(separator: "\n    "))
  /// A change to the main component, and what is to be true after it.
  func did(_ w: String, keep: Bool = false, _ f: () throws -> Step, _ then: (() -> [(String, Bool, String)])? = nil) throws {
    guard keep || wanted(w) else { return }; try b.one(w, keep: true, f); if let then { for (q, y, more) in then() { k.check("\(w): \(q)", y, more) } }; if !keep { let st = b.last!; _ = s.revert(st, b.g.archive); _ = b.tell() } }
  func edit(_ n: Node, _ e: Edit...) -> () throws -> Step { { try s.change([(n, e)]) } }
  let all = [plain, own, outer, big, there]; func inner() -> Node { b.kid(outer, "Card") }

  b.lags = true
  // The main component itself
  try did("fill", edit(main, .fill([0.5, 0.5, 0]))) { [("an instance follows", color(plain) == [0.5, 0.5, 0], ""), ("one with its own doesn't", color(own) == [0, 1, 0], ""), ("one in an instance does", color(inner()) == [0.5, 0.5, 0], "")] }
  try did("no fill", edit(main, .paint(.fills, .remove(0)))) { [("an instance follows", plain.p.fills?.isEmpty ?? true, "\(plain.p.fills?.count ?? 0)")] }
  try did("corners", edit(main, .radius(3))) { [("follows", plain.p.radii == [3, 3, 3, 3], "\(plain.p.radii ?? [])"), ("own", own.p.radii == [20, 20, 20, 20], ""), ("twice as large", big.p.radii == [6, 6, 6, 6], "\(big.p.radii ?? [])")] }
  try did("one corner", edit(main, .look(.corners([1, nil, nil, nil])))); try did("no corners", edit(main, .radius(0)))
  try did("stroke weight", edit(main, .strokeWeight(7))); try did("stroke gone", edit(main, .paint(.strokes, .remove(0)))); try did("stroke of one side", edit(main, .look(.sides([5, nil, nil, nil])))); try did("dashes", edit(main, .look(.dash([4, 4])))); try did("stroke outside", edit(main, .look(.side(2))))
  try did("effect", edit(main, .effect(.add(1)))); try did("opacity", edit(main, .opacity(0.3))) { [("follows", abs((plain.p.opacity ?? 1) - 0.3) < 0.001, ""), ("own", abs((own.p.opacity ?? 1) - 0.5) < 0.001, "")] }
  try did("blend", edit(main, .look(.blend(3)))); try did("corner smoothing", edit(main, .look(.smoothing(0.6)))); try did("clip", { try s.recorded { try s.setClip(main, false) } })
  try did("gap", edit(main, .flow(.gap(20)))) { [("follows", plain.p.gap == 20, ""), ("own", own.p.gap == 30, "")] }; try did("padding", edit(main, .flow(.pads([20, 20, 20, 20])))); try did("alignment", edit(main, .flow(.align(main: 1, cross: 1)))); try did("wrap", edit(main, .flow(.direction(1)), .flow(.wrap(true)))); try did("space between lines", { try s.recorded { _ = try s.change([(main, [.flow(.direction(1)), .flow(.wrap(true))])]); _ = try s.change([(main, [.flow(.crossGap(9))])]) } })
  try did("limits", edit(main, .flow(.limits(0, least: 50, most: 900)))); try did("no auto layout", edit(main, .flow(.direction(0)))); try did("a grid", edit(main, .flow(.grid)))
  try did("resized", edit(main, .resize(CGSize(width: 260, height: 180)))) { [("follows", abs(plain.p.size!.width - 260) < 0.1, "\(plain.p.size!)"), ("own width stays", abs(own.p.size!.width - 300) < 0.1, "\(own.p.size!)"), ("twice as large", abs(big.p.size!.width - 520) < 0.1, "\(big.p.size!)")] }
  try did("renamed", { try s.rename([(main, "Tile")]) }) { [("an instance is called the same", plain.p.name == "Tile" && big.p.name == "Tile", plain.p.name ?? ""), ("one with its own name isn't", own.p.name == "Own", own.p.name ?? ""), ("one in a component too", b.kid(holderMain, "Tile").p.name == "Tile", ""), ("and in its instance", b.kid(outer, "Tile").p.name == "Tile", "")] }
  try did("tied opacity", { try s.bind([main], Bound.opacity, to: half) }) { [("follows", s.bindings(plain)[31] == half && s.bindings(b.kid(night, "Card"))[31] == half, ""), ("own value isn't tied", s.bindings(own)[31] == nil, ""), ("in the other mode", abs((there.p.opacity ?? 1) - 0.25) < 0.001, "\(there.p.opacity ?? 1)")] }
  try did("tied gap", { try s.bind([main], Bound.gap, to: space) }); try did("tied width", { try s.bind([main], Bound.width, to: space) }); try did("tied fill", edit(main, .paint(.fills, .follow(0, back)))) { [("in the other mode", color(there) == [0, 0, 1], "\(color(there))")] }
  try did("a mode of its own", { try s.recorded { _ = try s.bind([main], Bound.opacity, to: half); _ = try m.choose(dark, for: set, on: [main]) } }) { [("follows", abs((plain.p.opacity ?? 1) - 0.25) < 0.001, "\(plain.p.opacity ?? 1)")] }
  try did("described", { try s.describe(main, note: "What it is for", link: "https://example.org") })
  // Sizes: instances grow along, also when the same step gives the component a variable for its size or another name. In a design without modes, so that nothing but the size counts.
  do { let q = try PartsBench("partsfollow, sizes", dir.appendingPathComponent("sizes")), s = q.s, only1 = try s.modes.addSet("Plain", modes: ["Value"]).1, w = try s.modes.add([.init("wide", .number, [.number(140)]), .init("high", .number, [.number(90)]), .init("seen", .bool, [.bool(false)])], to: only1).1
    let f = try q.k.make("FRAME", "Card", (0, 0, 100, 60)); _ = try q.k.make("ROUNDED_RECTANGLE", "Box", (10, 10, 20, 20), in: f); let main = try s.makeComponent([f]).1; let h = try q.k.make("FRAME", "Hold", (0, 200, 200, 200)); _ = try s.placeCopy(of: main.index, in: h, at: CGPoint(x: 100, y: 300)); let hold = try s.makeComponent([h]).1
    func copy(_ i: Int, _ x: CGFloat) throws -> Node { try s.placeCopy(of: i, in: q.p, at: CGPoint(x: x, y: 100)).1 }; let a = try copy(main.index, 400), big = try s.scale([try copy(main.index, 700)], by: 2, about: .zero).1[0], o = try copy(hold.index, 1800), own = try copy(main.index, 2200); _ = try s.change([(own, [.resize(CGSize(width: 77, height: 60))])]); q.lags = true; q.settle()
    func sizes() -> String { [a, big, hold.children[0], o.children[0], own].map { "\(Int(($0.p.size?.width ?? 0).rounded()))x\(Int(($0.p.size?.height ?? 0).rounded()))" }.joined(separator: " ") }
    func grows(_ w: String, _ want: String, _ f: () throws -> Step) throws { try q.one(w, keep: true, f); k.check("sizes, \(w)", sizes() == want, "\(sizes()), should be \(want)"); _ = s.revert(q.last!, q.g.archive); _ = q.tell() }
    k.check("sizes, made", sizes() == "100x60 200x120 100x60 100x60 77x60", sizes())
    try grows("a variable for the width", "140x60 280x120 140x60 140x60 77x60") { try s.bind([main], Bound.width, to: w[0]) }
    try grows("variables for both", "140x90 280x180 140x90 140x90 77x90") { try s.recorded { _ = try s.bind([main], Bound.width, to: w[0]); _ = try s.bind([main], Bound.height, to: w[1]) } }
    try grows("larger and another name", "150x60 300x120 150x60 150x60 77x60") { try s.recorded { _ = try s.change([(main, [.resize(CGSize(width: 150, height: 60))])]); _ = try s.rename([(main, "Tile")]) } }
    _ = try s.bind([main], Bound.width, to: w[0]); _ = q.tell(); q.settle(); k.check("sizes, tied", sizes() == "140x60 280x120 140x60 140x60 77x60", sizes())
    try grows("let go, then larger", "160x60 320x120 160x60 160x60 77x60") { try s.change([(main, [.resize(CGSize(width: 160, height: 60))])]) }
    // Whether it shows is each instance's own, as whether it is hidden is: a component that follows a variable there takes no instance along, also not when the file is written.
    func shows() -> [Bool] { [main, a, big, hold.children[0], o.children[0], own].map { $0.p.visible != false } }; let all = [true, true, true, true, true, true], alone = [false, true, true, true, true, true]; k.check("sizes, all of them show", shows() == all, "\(shows())")
    try q.one("a variable for the visibility", keep: true) { try s.bind([main], [10], to: w[2]) }; k.check("sizes, only the component is hidden", shows() == alone, "\(shows())"); k.check("sizes, no instance follows it", [a, big, own].allSatisfy { s.bindings($0)[10] == nil })
    _ = try s.bind([main], Bound.width, to: w[0]); _ = q.tell(); k.check("sizes, nor with the next variable", shows() == alone && s.bindings(a)[10] == nil && s.bindings(a)[12] != nil, "\(shows())")
    try q.again("sizes, visibility", q.tell()) { e, page in let l = page.children.map { "\($0.p.type ?? "") \($0.p.visible != false)" }; k.check("sizes, only the component is hidden after saving", !l.contains("INSTANCE false") && l.contains("INSTANCE true") && l.contains("SYMBOL false"), "\(l)") }
    _ = try s.bind([a], [10], to: w[2]); k.check("sizes, an instance can follow one itself", shows() == [false, false, true, true, true, true] && s.bindings(a)[10] == w[2], "\(shows())")
    _ = try s.bind([main], [10], to: nil); k.check("sizes, and stays with it", s.bindings(a)[10] == w[2] && s.bindings(main)[10] == nil); _ = q.tell(); q.settle()
    k.check("sizes: the rest", q.k.end()) }
  // Its layers
  try did("box: fill", edit(box, .fill([0.5, 0.5, 0]))) { [("follows", color(b.kid(plain, "Box")) == [0.5, 0.5, 0], ""), ("own", color(b.kid(own, "Box")) == [0, 1, 1], "")] }
  try did("box: larger", edit(box, .resize(CGSize(width: 90, height: 70)))); try did("box: hidden", edit(box, .visible(false))); try did("box: renamed", { try s.rename([(box, "Tile")]) }) { [("follows", b.kid(plain, "Tile").p.name == "Tile", ""), ("its changes stay", color(b.kid(own, "Tile")) == [0, 1, 1], "")] }
  try did("words", { try k.say("Something longer", label) }) { [("follows", b.kid(plain, "Label").p.text == "Something longer", ""), ("own", b.kid(own, "Label").p.text == "Own words", "")] }
  try did("larger letters", { try s.changeText(label) { var x = try $0.textModel(label); try $0.restyle(&x, nil, .size(24)); try $0.write(label, x) } })
  try did("box gone", { try s.delete([box]) }) { [("gone", plain.children.allSatisfy { $0.p.name != "Box" } && own.children.allSatisfy { $0.p.name != "Box" }, "")] }; try did("a new layer", { try s.recorded { _ = try s.create("ROUNDED_RECTANGLE", name: "New", in: main, frame: CGRect(x: 0, y: 0, width: 30, height: 30)) } }); try did("another order", { try s.move([box], into: main, at: main.children.count) })
  try did("row: gap", edit(row, .flow(.gap(40)))); try did("nested one exchanged", { try s.swap(b.kid(main, "Icon"), to: starMain.index) }) { [("follows", b.kid(plain, "Star").p.type == "INSTANCE" || s.component(of: plain.children.last!) == starMain.index, "")] }
  try did("icon: ring", edit(b.kid(iconMain, "Ring"), .fill([1, 0, 1]))); try did("icon larger", edit(iconMain, .resize(CGSize(width: 40, height: 40)))); try did("icon renamed", { try s.rename([(iconMain, "Sign")]) }) { [("in the component", b.kid(main, "Sign").p.name == "Sign", ""), ("in instances", b.kid(plain, "Sign").p.name == "Sign" && b.kid(inner(), "Sign").p.name == "Sign", "")] }
  _ = (all, light)
  return k.end()
}
