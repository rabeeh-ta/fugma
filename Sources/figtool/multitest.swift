import Foundation
import CoreGraphics
import FigCodec

/// figtool folder multitest : editing the variants of a set together. Which layers stand for each other, what comes in, what moves, and what is made around others.
func multiTest(_ dir: URL) throws -> Bool {
  let k = try PartsKit("multitest", dir), s = k.s, p = k.p, all = CGRect(x: -50, y: -50, width: 1300, height: 700)
  /// A variant: a background, a row that arranges two layers, and a text called what it says. They differ in size and in words; the last one has no row.
  func one(_ name: String, _ x: Int, _ z: (Int, Int), _ words: String, row: Bool = true, dots: Int = 2) throws -> Node {
    let f = try k.make("FRAME", name, (x, 20, z.0, z.1)); _ = try k.make("ROUNDED_RECTANGLE", "Back", (4, 4, z.0 - 8, 20), in: f)
    if row { let r = try k.make("FRAME", "Row", (10, 40, 100, 30), in: f), a = try k.make("ELLIPSE", "Dot", (300, 0, 10, 10)), b = try k.make("ROUNDED_RECTANGLE", "Bar", (320, 0, 30, 10)); _ = try s.change([(r, [.flow(.direction(1)), .flow(.gap(6))])]); _ = try s.move([a, b], into: r, at: 0) }
    for i in 0..<dots { _ = try k.make("ELLIPSE", "Mark", (z.0 - 20 - i * 20, z.1 - 16, 10, 10), in: f) }
    _ = try k.words("Title", "Heading", in: f, at: CGPoint(x: 8, y: 80)); var m = TextModel(); m.base.size = 12; m.autoSize = 1; m.replace(0..<0, with: words, style: 0); _ = try s.recorded { _ = try s.createText(m, in: f, at: CGPoint(x: 8, y: 100)) }; return f }
  let a = try one("Small", 20, (160, 140), "Hello"), b = try one("Medium", 220, (220, 160), "Good day"), c = try one("Plain", 480, (180, 150), "", row: false, dots: 1)
  // A text without words is no text; the third variant has none that is called what it says.
  if let t = c.children.last, t.p.text ?? "" == "" { _ = try s.delete([t]) }
  let set = try s.makeSet([a, b, c]).1, v = set.children; k.check("a set of three", s.isVariantSet(set) && v.count == 3 && v.allSatisfy { $0.p.type == "SYMBOL" }, k.now)
  func kid(_ n: Node, _ name: String, _ nth: Int = 0) -> Node? { let l = n.children.filter { $0.p.name == name }; return l.indices.contains(nth) ? l[nth] : nil }
  func names(_ n: Node) -> [String] { n.children.map { $0.p.name ?? "" } }
  let (small, medium, plain) = (v.first { ($0.p.name ?? "").hasSuffix("Small") }!, v.first { ($0.p.name ?? "").hasSuffix("Medium") }!, v.first { ($0.p.name ?? "").hasSuffix("Plain") }!)
  let copy = try s.placeCopy(of: medium.index, in: p, at: CGPoint(x: 900, y: 150)).1, copyBox = CGRect(x: 780, y: 50, width: 260, height: 220)
  func same(_ l: [Node], _ want: [Node?]) -> Bool { l.count == want.count && want.allSatisfy { w in l.contains { $0 === w } } }

  // Which layers stand for each other
  k.check("the set is found", s.variantSet(around: kid(small, "Row")!.children[0]) === set && s.variantSet(around: set) === set && s.variantSet(around: copy) == nil); k.check("and the variant", s.variant(around: kid(medium, "Row")!.children[1], in: set) === medium && s.variant(around: set, in: set) == nil && s.variant(around: copy, in: set) == nil)
  k.check("a variant matches the others", same(s.matching([small]), v)); k.check("the same name", same(s.matching([kid(small, "Back")!]), v.map { kid($0, "Back") }))
  k.check("deeper, where there is a row", same(s.matching([kid(medium, "Row")!.children[0]]), [small, medium].map { kid($0, "Row")!.children[0] }))
  k.check("the second of two with one name", same(s.matching([kid(small, "Mark", 1)!]), [kid(small, "Mark", 1), kid(medium, "Mark", 1)]), "\(s.matching([kid(small, "Mark", 1)!]).count)")
  let own = small.children.last!, theirs = medium.children.last!; k.check("a text called what it says", own.p.text == "Hello" && same(s.matching([own]), [own, theirs]), "\(own.p.name ?? "") \(s.matching([own]).map { $0.p.text ?? "" })"); k.check("never a text with a name of its own", !s.matching([own]).contains { $0.p.name == "Heading" } && same(s.matching([kid(small, "Heading")!]), v.map { kid($0, "Heading") }))
  k.check("sorted by variant, the last one first", s.byVariant([kid(small, "Back")!, kid(medium, "Back")!, kid(small, "Mark")!, kid(medium, "Mark")!], in: set).map { $0.variant.index } == [medium.index, small.index])

  // Something new in one of them
  let seen = k.picture(copyBox); var made: [Node] = []
  func insert(_ name: String, in q: Node, _ at: Int? = nil) throws -> Step { let was = s.total(); return try s.recorded { let n = try s.create("ROUNDED_RECTANGLE", name: name, in: at == nil ? q : p, frame: CGRect(x: 60, y: 60, width: 20, height: 12)); _ = try s.change([(n, [.fill([1, 0, 0])])]); if let at { _ = try s.move([n], into: q, at: at) }; made = try s.repeatNew(since: was, of: set) } }
  try k.whole("a rectangle in one variant") { try insert("New", in: small) }; k.check("comes into all", made.count == 2 && v.allSatisfy { kid($0, "New")?.p.size == CGSize(width: 20, height: 12) } && kid(plain, "New")!.p.transform == kid(small, "New")!.p.transform); k.check("the instance shows it", PartsKit.differs(k.picture(copyBox), seen) > 100 && kid(copy, "New") != nil)
  k.check("they match from now on", same(s.matching([kid(medium, "New")!]), v.map { kid($0, "New") }))
  try k.whole("between two layers of a row") { try insert("Between", in: kid(small, "Row")!, 1) }; k.check("between the same two there", [small, medium].allSatisfy { names(kid($0, "Row")!) == ["Dot", "Between", "Bar"] } && made.count == 1, "\(names(kid(medium, "Row")!))"); k.check("no row, no layer", kid(plain, "Between") == nil)
  k.check("the row makes room", kid(medium, "Row")!.children[2].p.transform!.tx == 42, "\(kid(medium, "Row")!.children.map { $0.p.transform!.tx })")
  try k.whole("at the very front") { try insert("First", in: kid(medium, "Row")!, 0) }; k.check("first there too", names(kid(small, "Row")!).first == "First", "\(names(kid(small, "Row")!))")
  let was = s.total(); try k.whole("a new layer in two of them") { try s.recorded { for q in [small, medium] { _ = try s.create("ELLIPSE", name: "Two", in: q, frame: CGRect(x: 0, y: 0, width: 9, height: 9)) }; made = try s.repeatNew(since: was, of: set) } }; k.check("isn't repeated", made.isEmpty && kid(plain, "Two") == nil)
  let outside = s.total(); _ = try s.recorded { _ = try s.create("ELLIPSE", name: "Out", in: p, frame: CGRect(x: 1100, y: 500, width: 9, height: 9)); made = try s.repeatNew(since: outside, of: set) }; k.check("nor something outside the set", made.isEmpty)
  k.refused("the component in itself") { _ = try s.placeCopy(of: small.index, in: small, at: .zero) }
  let count = s.total(); _ = try s.recorded { _ = try s.group([kid(plain, "Back")!], frame: false); made = try s.repeatNew(since: count, of: set) }; k.check("a group around a layer that was there isn't repeated", made.isEmpty && names(small).filter { $0 == "Back" }.count == 1)

  // Into another frame, each in its own variant
  let new = [small, medium, plain].map { kid($0, "New")! }, parts = s.byVariant([new[2], new[1], new[0]], in: set).map(\.layers), to = s.places(parts, of: set, into: kid(small, "Row")!, at: 2)
  k.check("each into its own row", to.map { $0.into.index } == [kid(small, "Row")!, kid(medium, "Row")!].map(\.index) && to.allSatisfy { $0.at == 2 }, "\(to.map { ($0.into.parent?.p.name ?? "", $0.at) })")
  try k.whole("moved into the rows") { try s.recorded { for m in to { _ = try s.drop(m.layers, into: m.into, at: m.at, by: .zero, copy: false) } } }; k.check("both rows have them at the same place", names(kid(small, "Row")!) == ["First", "Dot", "New", "Between", "Bar"] && names(kid(medium, "Row")!) == names(kid(small, "Row")!), "\(names(kid(medium, "Row")!))"); k.check("the third keeps its own", kid(plain, "New") === new[2])
  k.check("out of the set all go together", s.places(parts, of: set, into: p, at: 0).count == 1 && s.places(parts, of: set, into: p, at: 0)[0].layers.count == 3)

  // Something around the layers of each
  let marks = s.matching([kid(small, "Mark")!, kid(small, "Heading")!]), order = s.byVariant(marks, in: set).map(\.layers); var groups: [Node] = []
  try k.whole("a group in every variant") { try s.recorded { groups = []; for l in order { let n = try s.group(l, frame: false).1; try s.edit(n, .rename(s.numbered("Group", near: p))); groups.append(n) }; try s.sameNames(groups.map { [$0] }) } }
  k.check("with one name", groups.count == 3 && Set(groups.compactMap(\.p.name)).count == 1, "\(groups.map { $0.p.name ?? "" })"); k.check("they match", same(s.matching([groups[0]]), groups))
  let deep = s.matching([groups[1].children[0]]); try k.whole("a color in the groups") { try s.change(deep.map { ($0, [.fill([0, 0, 1])]) }) }; k.check("reaches all of them", deep.count == 3 && deep.allSatisfy { $0.p.fills?.first?.color.prefix(3) == [0, 0, 1] } && kid(copy, groups[0].p.name!)!.children[0].p.fills?.first?.color.prefix(3) == [0, 0, 1])

  // Points of a shape
  let backs = s.matching([kid(small, "Row")!.children.last!]); var flat: [Node] = []; try k.whole("shapes with points") { try s.recorded { for n in backs { flat.append(try s.flatten([n]).1) }; try s.sameNames(flat.map { [$0] }) } }; flat = [small, medium].map { kid($0, "Row")!.children.last! }
  var q = try s.points(of: flat[0]); let end = q.net.points.indices.max { q.net.points[$0].at.x < q.net.points[$1].at.x }!; q.net.points[end].at.x += 12; let far = Settled(q); try k.whole("a point pulled in one") { try s.setPoints(flat[0], far, inVariantsOf: set).0 }
  flat = [small, medium].map { kid($0, "Row")!.children.last! }; k.check("is pulled in both", flat[0].p.size == flat[1].p.size && flat[0].p.size!.width > 40 && (try? s.points(of: flat[1]).net) == (try? s.points(of: flat[0]).net), "\(flat.map { $0.p.size ?? .zero })")

  // Away
  let gone = s.matching([kid(small, "Row")!]); try k.whole("the rows deleted") { try s.delete(gone) }; k.check("none is left", v.allSatisfy { kid($0, "Row") == nil } && kid(copy, "Row") == nil)
  try k.again(all) { e, r in let set = r.children.first { e.scene.isVariantSet($0) }!, m = e.scene.matching([kid(set.children[0], "New") ?? set.children[0]]); k.check("they still match", !m.isEmpty && set.children.count == 3) }
  // Many variants with many layers: a click and a box around everything
  let home = try k.make("FRAME", "Many", (0, 2000, 200, 200)); for i in 0..<40 { _ = try k.make(i % 2 == 0 ? "ELLIPSE" : "ROUNDED_RECTANGLE", "Layer \(i)", (i * 4, i * 4, 20, 20), in: home) }
  let first = try s.makeComponent([home]).1; let lot = try s.addVariant(first).1.parent!; for _ in 0..<58 { _ = try s.addVariant(lot.children[0]) }
  func time(_ f: () -> Int) -> (Int, Double) { let t = DispatchTime.now().uptimeNanoseconds, n = f(); return (n, Double(DispatchTime.now().uptimeNanoseconds - t) / 1e6) }
  let click = time { s.matching([lot.children[0].children[20]]).count }, whole = time { s.matching(lot.children[0].children).count }; k.check("60 variants match", click.0 == 60 && whole.0 == 2400, "\(click.0) \(whole.0)")
  print(String(format: "   60 variants with 40 layers: one layer %.1f ms, all layers of a variant %.1f ms", click.1, whole.1)); k.check("a click stays quick", click.1 < 60, "\(click.1) ms")
  return k.end()
}
