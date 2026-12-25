import Foundation
import CoreGraphics
import FigCodec

/// figtool folder settest : components that go into a set of variants, variants that leave one, and copies of variants.
func setTest(_ dir: URL) throws -> Bool {
  let k = try PartsKit("settest", dir), s = k.s, p = k.p, all = CGRect(x: -50, y: -50, width: 1500, height: 1100)
  func component(_ name: String, _ x: Int, _ y: Int, _ c: [CGFloat], prop: String? = nil, says: String = "Label", w: Int = 100) throws -> Node {
    let f = try k.make("FRAME", name, (x, y, w, 40)); _ = try s.change([(f, [.fill(c)])]); let t = try k.words(says, "Words", in: f); let m = try s.makeComponent([f]).1
    if let prop { _ = try s.makeProperty(t, .text, name: prop) }; return m }
  let small = try component("Button/Small", 20, 20, [1, 0, 0], prop: "Label", says: "Small"), large = try component("Button/Large", 20, 80, [0, 1, 0], prop: "Label", says: "Large"), set = try s.combine([small, large]).1
  _ = try s.change([(set, [.resize(CGSize(width: 400, height: 300))])])
  k.check("a set of two", s.isVariantSet(set) && s.variantGrid(set).map(\.values) == [["Small", "Large"]], "\(s.variantGrid(set))")
  let axis = s.variantGrid(set)[0].name
  func grid() -> [String] { s.variantGrid(set).map { "\($0.name): \($0.values.joined(separator: ","))" } }
  func titles() -> [String] { set.children.map { $0.p.name ?? "" } }
  func words(_ n: Node) -> String { n.children.first { $0.p.type == "TEXT" }?.p.text ?? "-" }

  // Instances of all of them, one with words of its own, one on another page
  let one = try s.placeCopy(of: small.index, in: p, at: CGPoint(x: 700, y: 50)).1, other = try s.placeCopy(of: large.index, in: p, at: CGPoint(x: 700, y: 120)).1
  _ = try s.setProperty(one, s.properties(one)[0].id, .text("Mine"))
  let chip = try component("Button/Tiny", 500, 300, [0, 0, 1], prop: "Label", says: "Tiny"), dot = try component("Dot", 500, 400, [1, 0, 1], prop: "Hint", says: "Dot"), box = try k.make("ROUNDED_RECTANGLE", "Box", (500, 500, 40, 40))
  let its = try s.placeCopy(of: chip.index, in: p, at: CGPoint(x: 700, y: 320)).1; _ = try s.setProperty(its, s.properties(its)[0].id, .text("Own words"))
  let copies = [one, other, its], shown = CGRect(x: 640, y: 0, width: 200, height: 400), before = k.picture(shown)

  // Where they may land
  let mid = CGPoint(x: set.pageFrame.maxX - 60, y: set.pageFrame.maxY - 40)
  k.check("a component lands in the set", s.destination(mid, [chip], in: p)?.into === set); k.check("another layer doesn't", s.destination(mid, [box], in: p)?.into !== set)
  k.check("not a component and another layer together", s.destination(mid, [chip, box], in: p)?.into !== set); k.check("over a variant it is the set too", s.destination(CGPoint(x: small.pageFrame.midX, y: small.pageFrame.midY), [chip], in: p)?.into === set)
  k.check("a variant dragged outside leaves", s.destination(CGPoint(x: 1000, y: 900), [small], in: p)?.into === p); k.check("with Space it stays", s.destination(CGPoint(x: 1000, y: 900), [small], in: p, keep: true) == nil); k.check("inside it is only moved", s.destination(mid, [small], in: p) == nil)
  k.refused("a rectangle in a set") { _ = try s.move([box], into: set, at: 0) }; k.refused("in a set through the list") { _ = try s.place([box], into: set, at: 0) }

  // In
  try k.whole("a component goes in") { try s.drop([chip], into: set, at: set.children.count, by: CGPoint(x: -250, y: -60), copy: false).0 }
  k.check("the same layer, called by the property", chip.parent === set && chip.p.name == "\(axis)=Tiny", chip.p.name ?? ""); k.check("a value more", grid() == ["\(axis): Small,Large,Tiny"], "\(grid())")
  k.check("where it was dropped", abs(chip.pageFrame.minX - 250) < 0.01 && abs(chip.pageFrame.minY - 240) < 0.01, "\(chip.pageFrame)"); k.check("the others didn't move, nor the set", set.p.size == CGSize(width: 400, height: 300) && small.pageFrame.minX == 20)
  k.check("one property for all of them", s.mainProperties(set).filter { $0.kind == .text }.map(\.name) == ["Label"]); k.check("its instance keeps its words", words(its) == "Own words" && s.component(of: its) == chip.index && s.properties(its).first?.changed == true, "\(s.properties(its))")
  k.check("no instance looks different", PartsKit.differs(k.picture(shown), before) == 0)
  try k.whole("one with another property") { try s.move([dot], into: set, at: set.children.count) }
  k.check("its name is the value", dot.p.name == "\(axis)=Dot", dot.p.name ?? ""); k.check("the set has both properties", Set(s.mainProperties(set).filter { $0.kind == .text }.map(\.name)) == ["Label", "Hint"], "\(s.mainProperties(set).map(\.name))")
  k.check("all variants know them", try set.children.allSatisfy { v in let (st, n) = try s.placeCopy(of: v.index, in: p, at: CGPoint(x: 0, y: 2000)), l = s.properties(n).map(\.name).sorted(); _ = s.revert(st, k.g.archive); return l == ["Hint", "Label"] })
  let far = try component("Far", 1200, 900, [0, 1, 1])
  try k.whole("through the list") { try s.place([far], into: set, at: 0) }; k.check("first in the list", set.children.first === far); k.check("placed below the others, inside the set", set.pageFrame.contains(far.pageFrame) && !set.children.contains { $0 !== far && $0.pageFrame.intersects(far.pageFrame) }, "\(far.pageFrame) \(set.pageFrame)")
  let same = try component("Button/Small", 900, 700, [0.5, 0.5, 0.5]); try k.whole("a value that is taken") { try s.move([same], into: set, at: 0) }; k.check("gets a number", same.p.name == "\(axis)=Small 2", same.p.name ?? "")

  // An instance of a newcomer switches to the other variants, and keeps its words
  try k.whole("an instance takes another variant") { try s.swap([its], to: s.variant(its, axis, "Large")!) }; k.check("shows it", s.component(of: its) == large.index && words(its) == "Own words", "\(words(its)) \(s.title(s.component(of: its) ?? 0))"); try k.whole("and back") { try s.swap([its], to: s.variant(its, axis, "Tiny")!) }

  // Out
  let seen = k.picture(shown)
  try k.whole("a variant goes out") { try s.drop([chip], into: p, at: p.children.count, by: CGPoint(x: 600, y: 400), copy: false).0 }
  k.check("on the page, called by the set and its value", chip.parent === p && chip.p.name == "\(set.p.name!)/Tiny" && !s.isVariantSet(chip), chip.p.name ?? ""); k.check("its value goes", !s.variantGrid(set)[0].values.contains("Tiny")); k.check("a component of its own", s.variantAxes(its).isEmpty && s.component(of: its) == chip.index)
  k.check("it keeps the properties", s.mainProperties(chip).map(\.name).sorted() == ["Hint", "Label"], "\(s.mainProperties(chip))"); k.check("instances keep their values", words(its) == "Own words" && s.properties(its).first { $0.name == "Label" }?.changed == true); k.check("and their look", PartsKit.differs(k.picture(shown), seen) == 0)
  try k.whole("a new value for it outside") { try s.setProperty(its, s.properties(its).first { $0.name == "Label" }!.id, .text("Again")) }; k.check("is shown", words(its) == "Again")
  try k.whole("in again") { try s.move([chip], into: set, at: 0) }; k.check("under the name it had", chip.p.name == "\(axis)=Tiny" && s.variantGrid(set).count == 1, "\(grid())"); k.check("no property twice", s.mainProperties(set).filter { $0.kind == .text }.count == 2, "\(s.mainProperties(set).map(\.name))"); k.check("the words are still there", words(its) == "Again")
  // Two at once, and the text of the main changes its instances after all that
  try k.whole("two at once") { try s.move([small, dot], into: p, at: 0) }; k.check("both are out", small.parent === p && dot.parent === p); try k.whole("both in") { try s.move([small, dot], into: set, at: 0) }
  try k.whole("a color of the variant") { try s.change([(chip, [.fill([1, 1, 0])])]) }; k.check("reaches its instance", its.p.fills?.first?.color.prefix(3) == [1, 1, 0], "\(its.p.fills?.first?.color ?? [])")

  // Between two sets, the last variant, and copies
  let a = try component("Tag/On", 20, 700, [0.2, 0.2, 0.2]), b = try component("Tag/Off", 20, 760, [0.4, 0.4, 0.4]), tags = try s.combine([a, b]).1
  try k.whole("from one set to another") { try s.move([a], into: set, at: 0) }; k.check("it is in the other one", a.parent === set && s.variantGrid(tags)[0].values == ["Off"] && s.variantGrid(set)[0].values.contains("On"), "\(grid()) \(a.p.name ?? "")")
  try k.whole("the last one leaves") { try s.move([b], into: p, at: 0) }; k.check("the empty set goes", !p.children.contains { $0 === tags })
  let n = set.children.count; var made: [Node] = []
  try k.whole("a copy of a variant") { let r = try s.duplicate([large], by: .zero); made = r.1; return r.0 }; k.check("is a variant", made.count == 1 && made[0].parent === set && set.children.count == n + 1 && made[0].pageFrame.minY > large.pageFrame.maxY && s.component(of: other) == large.index, made.first?.p.name ?? "")
  let z = set.p.size; try k.whole("a copy at a distance") { let r = try s.duplicate([large], by: CGPoint(x: 150, y: 0)); made = r.1; return r.0 }; k.check("stays that far away", made[0].pageFrame.minX == large.pageFrame.minX + 150 && made[0].pageFrame.minY == large.pageFrame.minY && set.p.size == z, "\(made[0].pageFrame)")
  try k.whole("a copy pulled out") { let r = try s.drop([large], into: p, at: p.children.count, by: CGPoint(x: 500, y: 600), copy: true); made = r.1; return r.0 }; k.check("an instance of it", made[0].parent === p && made[0].p.type == "INSTANCE" && s.component(of: made[0]) == large.index && set.children.count == n + 2 && large.parent === set && made[0].pageFrame.minX == large.pageFrame.minX + 500, made[0].p.name ?? "")

  // A frame that only holds components isn't a set
  let shelf = try k.make("FRAME", "Shelf", (1000, 100, 300, 300)), far2 = try component("Other", 1200, 1000, [0, 1, 1]); try k.whole("components in a frame") { try s.move([b, made[0], far2], into: shelf, at: 0) }; try k.whole("and out") { try s.move([b], into: p, at: 0) }
  k.refused("a group of variants") { _ = try s.group([small, large], frame: false) }; k.refused("taking the set apart") { _ = try s.ungroup([set]) }
  // Another page
  let q = try s.addPage("Page 2", at: 1); try k.whole("a variant goes to another page") { try s.send([small], to: q.1) }; k.check("it left the set", !set.children.contains { $0 === small } && s.component(of: one) == small.index && words(one) == "Mine")
  try k.again(all)
  return k.end()
}
