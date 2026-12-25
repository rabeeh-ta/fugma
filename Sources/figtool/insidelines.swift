import Foundation
import CoreGraphics
import FigCodec

/// figtool folder insidelines : lines in an instance, with a width and dashes of their own.
func insideLines(_ dir: URL) throws -> Bool {
  let k = try PartsKit("insidelines", dir), s = k.s, p = k.p, all = CGRect(x: 0, y: 0, width: 500, height: 400)
  func line(_ name: String, _ y: CGFloat, in q: Node, _ end: LineCap = .none) throws -> Node { var n: Node!; _ = try s.recorded { n = try s.createLine(in: q, from: CGPoint(x: 10, y: y), to: CGPoint(x: 110, y: y), end: end); _ = try s.change([(n, [.rename(name)])]) }; return n }
  let f = try k.make("FRAME", "Divider", (20, 20, 120, 80)); _ = try s.change([(f, [.fill([1, 1, 1])])]); let a = try line("Rule", 20, in: f), b = try line("Arrow", 50, in: f, .arrow), main = try s.makeComponent([f]).1
  let one = try s.placeCopy(of: main.index, in: p, at: CGPoint(x: 280, y: 60)).1, two = try s.placeCopy(of: main.index, in: p, at: CGPoint(x: 280, y: 160)).1
  func at(_ n: Node, _ name: String) -> Node { n.children.first { $0.p.name == name }! }
  // How much of a strip along a line is painted: its width and its dashes both show in it.
  func ink(_ n: Node) -> Int { let r = n.pageFrame, d = k.picture(CGRect(x: r.minX, y: r.minY - 10, width: 100, height: 20)); return stride(from: 0, to: d.count, by: 4).reduce(0) { $0 + (d[$1 + 3] > 128 && d[$1] < 128 ? 1 : 0) } }
  k.check("a line of 1 pixel in the instance", ink(at(one, "Rule")) == 100, "\(ink(at(one, "Rule")))"); let arrow = ink(at(one, "Arrow"))

  try k.whole("a wider line") { try s.change([(at(one, "Rule"), [.strokeWeight(4)])]) }
  k.check("four times as much is painted", ink(at(one, "Rule")) == 400, "\(ink(at(one, "Rule")))"); k.check("the component and the other instance stay", ink(a) == 100 && ink(at(two, "Rule")) == 100 && a.p.strokeWeight == 1)
  k.check("it is told as a difference in the stroke", s.differences(one).map(\.what) == ["Stroke"], "\(s.differences(one).map(\.what))")
  try k.whole("dashes") { try s.change([(at(one, "Rule"), [.look(.dash([10, 10]))])]) }; k.check("half of it is painted", ink(at(one, "Rule")) == 200, "\(ink(at(one, "Rule")))"); k.check("the component has none", a.p.dash == nil)
  try k.whole("the arrow wider") { try s.change([(at(one, "Arrow"), [.strokeWeight(2)])]) }; let wide = ink(at(one, "Arrow")); k.check("with its head", wide > arrow * 2, "\(arrow) \(wide)")

  // The component changes afterwards: what the instance has of its own stays, the rest follows
  try k.whole("dashes in the component") { try s.change([(b, [.look(.dash([5, 5]))])]) }
  k.check("the wider arrow has them too", at(one, "Arrow").p.dash == [5, 5] && at(one, "Arrow").p.strokeWeight == 2 && ink(at(one, "Arrow")) < wide - 60, "\(wide) \(ink(at(one, "Arrow")))")
  try k.whole("a wider line in the component") { try s.change([(a, [.strokeWeight(8)])]) }; k.check("doesn't reach the one with its own", ink(at(one, "Rule")) == 200 && ink(at(two, "Rule")) == 800, "\(ink(at(one, "Rule"))) \(ink(at(two, "Rule")))")
  try k.whole("no dashes in this one") { try s.change([(at(one, "Arrow"), [.look(.dash([]))])]) }; k.check("although the component has them", ink(at(one, "Arrow")) == wide && b.p.dash == [5, 5], "\(ink(at(one, "Arrow"))) \(wide)")
  try k.whole("no width") { try s.change([(at(two, "Rule"), [.strokeWeight(0)])]) }; k.check("nothing is painted", ink(at(two, "Rule")) == 0, "\(ink(at(two, "Rule")))")

  // In an instance inside another component
  let card = try k.make("FRAME", "Card", (20, 220, 200, 120)); _ = try s.change([(card, [.fill([1, 1, 1])])]); let inner = try s.placeCopy(of: main.index, in: card, at: CGPoint(x: 90, y: 270)).1; _ = inner; let cards = try s.makeComponent([card]).1, deep = try s.placeCopy(of: cards.index, in: p, at: CGPoint(x: 380, y: 290)).1
  func nested() -> Node { at(deep.children[0], "Rule") }
  try k.whole("a line two instances deep") { try s.change([(nested(), [.strokeWeight(3)])]) }; k.check("is drawn that way", ink(nested()) == 300 && ink(at(cards.children[0], "Rule")) == 800, "\(ink(nested()))")
  k.refused("the ends of a line in an instance") { _ = try s.change([(at(one, "Rule"), [.line(.caps(start: 3, end: 3))])]) }; k.refused("its length") { _ = try s.change([(at(one, "Rule"), [.resize(CGSize(width: 50, height: 0))])]) }
  try k.again(all)
  try k.whole("reset") { try s.reset(one, s.differences(one)) }; k.check("as the component", ink(at(one, "Rule")) == 800 && s.differences(one).isEmpty, "\(ink(at(one, "Rule")))")
  try k.again(all)
  return k.end()
}
