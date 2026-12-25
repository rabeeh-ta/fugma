import Foundation
import CoreGraphics
import FigCodec

/// figtool folder followtest : variant properties that a variable decides: which variant shows, in frames with other modes, in instances in instances, and what picking one by hand does.
func followTest(_ dir: URL) throws -> Bool {
  let k = try PartsKit("followtest", dir), s = k.s, p = k.p, m = s.modes, all = CGRect(x: 0, y: 0, width: 1400, height: 1000)
  func at(_ n: Node, _ way: String...) -> Node { way.reduce(n) { q, w in q.children.first { $0.p.name == w }! } }
  func now(_ n: Node) -> String { s.component(of: n).map(s.title) ?? "-" }
  func size(_ n: Node) -> CGSize { n.p.size ?? .zero }

  // A set of two sizes, with words of another size, another color and one layer more in the large one
  func tag(_ name: String, _ y: Int, _ pad: CGFloat, _ letters: CGFloat, _ color: [CGFloat], extra: Bool) throws -> Node {
    let f = try k.make("FRAME", name, (20, y, 100, 40)); _ = try s.change([(f, [.fill(color), .radius(6), .flow(.direction(1)), .flow(.gap(6)), .flow(.pads([pad, pad, pad, pad])), .flow(.size(0, .hug)), .flow(.size(1, .hug))])])
    _ = try s.change([(try k.make("ELLIPSE", "Dot", (0, 0, 10, 10), in: f), [.fill([1, 0, 0])])]); _ = try k.words("Tag", "Label", in: f, size: letters); if extra { _ = try s.change([(try k.make("ELLIPSE", "End", (0, 0, 14, 14), in: f), [.fill([0, 0, 1])])]) }; return try s.makeComponent([f]).1 }
  let set = try s.makeSet([tag("small", 20, 6, 12, [0.9, 0.9, 1], extra: false), tag("Large", 100, 14, 20, [1, 0.9, 0.9], extra: true)]).1; _ = try s.renameAxis(set.children[0], s.variantGrid(set.children[0])[0].name, to: "Size")
  let small = set.children[0].index, large = set.children[1].index; k.check("two sizes", s.title(small) == "Size=small" && s.title(large) == "Size=Large", "\(s.title(small)) \(s.title(large))")
  let sizes = try m.addSet("Room", modes: ["Tight", "Wide"]).1, modes = m.modes(of: sizes).map(\.id), v = try m.add([.init("size", .text, [.text("small"), .text("large")]), .init("none", .text, [.text("tiny"), .text("large")]), .init("wide", .bool, [.bool(false), .bool(true)]), .init("count", .number, [.number(1), .number(2)])], to: sizes).1
  func place(_ i: Int, _ x: CGFloat, _ y: CGFloat, in q: Node? = nil) throws -> Node { try s.placeCopy(of: i, in: q ?? p, at: CGPoint(x: x, y: y)).1 }
  func room(_ name: String, _ x: Int, _ y: Int) throws -> Node { let f = try k.make("FRAME", name, (x, y, 200, 90)); _ = try s.change([(f, [.fill([1, 1, 1])])]); return f }

  // Letting a variable decide
  let plain = try room("Plain", 300, 20), wide = try room("Wide", 300, 140), one = try place(small, 360, 60, in: plain), two = try place(small, 360, 180, in: wide)
  k.check("nothing decides to begin with", s.variantLinks(one).isEmpty && s.variantLink(one, "Size") == nil); k.refused("a variable without a variant for it") { _ = try s.bindVariant([one], "Size", to: v[1]) }; k.refused("a property that isn't there") { _ = try s.bindVariant([one], "Tone", to: v[0]) }
  let bare = k.now, linked = try s.bindVariant([one, two], "Size", to: v[0]); k.check("the link is there", s.variantLink(one, "Size")?.to == v[0] && s.variantLink(two, "Size")?.to == v[0]); k.check("nothing looks different yet", k.now == bare)
  let undone = s.revert(linked, k.g.archive); k.check("one undo takes it away", s.variantLinks(one).isEmpty); _ = s.revert(undone, k.g.archive); k.check("and it comes back", s.variantLinks(one).count == 1)

  // Modes of a frame
  try did("a mode for a frame") { try m.choose(modes[1], for: sizes, on: [wide]) }
  let ref = try place(large, 900, 60); k.check("the other variant shows, whatever the capitals", now(two) == "Size=Large" && now(one) == "Size=small", "\(now(one)) \(now(two))"); k.check("as large as that one", size(two) == size(ref), "\(size(two)) \(size(ref))")
  k.check("it goes on following", s.variantLink(two, "Size")?.to == v[0]); k.check("and the file says so too", s.turned([p]).isEmpty); try k.again(all) { e, q in k.check("the link after opening again", e.scene.variantLink(q.children.first { $0.p.name == "Wide" }!.children[0], "Size")?.to != nil) }
  let back = try m.choose(nil, for: sizes, on: [wide]); k.check("without the mode the first one is back", now(two) == "Size=small"); _ = s.revert(back, k.g.archive)

  // What was changed in the copy comes along
  let mine = try place(small, 360, 300); _ = try s.bindVariant([mine], "Size", to: v[0]); _ = try k.say("Words of its own", at(mine, "Label")); _ = try s.change([(at(mine, "Dot"), [.opacity(0.5)]), (mine, [.radius(2)])]); let first = PartsKit.text(mine, s)
  let hand = try place(small, 700, 300); _ = try k.say("Words of its own", at(hand, "Label")); _ = try s.change([(at(hand, "Dot"), [.opacity(0.5)]), (hand, [.radius(2)])]); _ = try s.swap([hand], to: large)
  func alike(_ w: String, _ a: Node, _ b: Node) { func bare(_ n: Node) -> String { var l = PartsKit.text(n, s).split(separator: "\n").map(String.init); l[0] = "\(n.p.size ?? .zero) \(n.p.radii ?? []) \(n.p.fills?.first?.color ?? [])"; return l.joined(separator: "\n") }; k.check(w, bare(a) == bare(b), "\n" + PartsKit.apart(bare(a), bare(b)))
    let d = PartsKit.differs(k.picture(a.pageFrame.insetBy(dx: -4, dy: -4)), k.picture(b.pageFrame.insetBy(dx: -4, dy: -4))); k.check(w + ": the same picture", d == 0, "\(d)") }
  try did("a mode for the instance itself") { try m.choose(modes[1], for: sizes, on: [mine]) }; alike("as if picked by hand", mine, hand); k.check("its own words", at(mine, "Label").p.text == "Words of its own"); try k.again(all)
  _ = try m.choose(nil, for: sizes, on: [mine]); k.check("and back to what it was", PartsKit.text(mine, s) == first, "\n" + PartsKit.apart(PartsKit.text(mine, s), first))

  // Only looked at in another mode: the file keeps its variant, until something in the copy is changed
  func look(_ q: [GUID: GUID]) { m.show(q); Relook.all(s, p) }
  /// As the window does it: the page is brought up to date after each change, and after undoing it.
  @discardableResult func did(_ w: String, _ f: () throws -> Step) throws -> Step {
    let was = k.now, st = try f(); Relook.all(s, p); let new = k.now; k.check(w + ": changes something", was != new); let file = try s.page(0); try s.rebuild(file); let t = PartsKit.text(file, s); k.check(w + ": as written", t == new, "\n" + PartsKit.apart(new, t))
    let b = s.revert(st, k.g.archive); Relook.all(s, p); k.check(w + ": one undo", k.now == was, "\n" + PartsKit.apart(k.now, was)); let r = s.revert(b, k.g.archive); Relook.all(s, p); k.check(w + ": and again", k.now == new, "\n" + PartsKit.apart(k.now, new)); return r }
  look([sizes: modes[1]]); let seen = mine; k.check("looking at another mode shows the other variant", now(seen) == "Size=Large" && size(seen) == size(hand), "\(now(seen)) \(size(seen)) \(size(hand))"); alike("looked at, as if picked by hand", seen, hand); k.check("the file has the other one still", !s.turned([seen]).isEmpty)
  let before = k.now; k.refused("a layer in it can't be changed meanwhile") { _ = try s.settle(s.turned(around: [at(seen, "End")])) }; k.check("and nothing was", k.now == before)
  look([:]); let after = mine; k.check("no longer looked at", now(after) == "Size=small" && at(after, "Label").p.text == "Words of its own", "\(now(after))")

  // Picking by hand, and letting go
  try did("another variant by hand") { try s.swap([after], to: large) }; k.check("by hand it no longer follows", s.variantLinks(after).isEmpty && now(after) == "Size=Large"); _ = try m.choose(modes[0], for: sizes, on: [after]); Relook.all(s, p); k.check("so a mode changes nothing", now(after) == "Size=Large"); try k.again(all)
  _ = try s.bindVariant([two], "Size", to: nil); k.check("let go of: it stays as it is", s.variantLinks(two).isEmpty && now(two) == "Size=Large"); _ = try m.choose(nil, for: sizes, on: [wide]); Relook.all(s, p); k.check("whatever the mode", now(two) == "Size=Large"); _ = try s.bindVariant([two], "Size", to: v[0]); k.check("following again picks the variant", now(two) == "Size=small")

  // In a component, in an instance in an instance
  let shell = try k.make("FRAME", "Shell", (20, 420, 260, 80)); _ = try s.change([(shell, [.fill([0.95, 1, 0.95]), .flow(.direction(1)), .flow(.gap(4)), .flow(.pads([8, 8, 8, 8])), .flow(.size(0, .hug)), .flow(.size(1, .hug))])]); let inner = try place(small, 60, 440, in: shell); _ = try k.make("ELLIPSE", "After", (0, 0, 12, 12), in: shell); _ = try s.bindVariant([inner], "Size", to: v[0])
  let outer = try s.makeComponent([shell]).1, box = try room("Box", 300, 420), deep = try place(outer.index, 400, 465, in: box); func nested(_ n: Node) -> Node { n.children.first { $0.p.type == "INSTANCE" }! }
  k.check("an instance in an instance follows as its component says", s.variantLink(nested(deep), "Size")?.to == v[0] && now(nested(deep)) == "Size=small"); let narrow = size(deep)
  try did("a mode around both") { try m.choose(modes[1], for: sizes, on: [box]) }; k.check("the one inside changes", now(nested(deep)) == "Size=Large" && now(nested(outer)) == "Size=small", "\(now(nested(deep)))"); k.check("what is around it grows", size(deep).width > narrow.width + 10, "\(size(deep)) \(narrow)"); k.check("and it goes on following", s.variantLink(nested(deep), "Size")?.to == v[0]); try k.again(all)
  try did("the one inside by hand") { try s.swap(nested(deep), to: small) }; k.check("no longer follows", s.variantLinks(nested(deep)).isEmpty && now(nested(deep)) == "Size=small"); k.check("the component still does", s.variantLinks(nested(outer)).count == 1); try k.again(all)
  try did("and following again") { try s.bindVariant([nested(deep)], "Size", to: v[0]) }; k.check("with the mode around it", now(nested(deep)) == "Size=Large", now(nested(deep))); try k.again(all)
  let other = try room("Other", 300, 540), third = try place(outer.index, 400, 585, in: other); _ = try m.choose(modes[1], for: sizes, on: [outer]); Relook.all(s, p); k.check("a mode of the component", now(nested(outer)) == "Size=Large" && now(nested(third)) == "Size=Large", "\(now(nested(outer))) \(now(nested(third)))"); k.check("written for the component", s.turned([outer]).isEmpty, "\(s.turned([outer]).count) \(size(outer))"); k.check("which is as large as what is in it now", abs(size(outer).width - size(nested(outer)).width - 32) < 0.1, "\(size(outer)) \(size(nested(outer)))"); try k.again(all)

  // The variable gets another value: everything that follows it changes, and saving keeps it
  _ = try m.choose(nil, for: sizes, on: [outer]); look([:]); let was = k.now, st = try m.assign(.text("LARGE"), to: v[0], mode: modes[0]); look([:]); k.check("another value of the variable", now(one) == "Size=Large", now(one)); k.check("the file has the other one until something is changed", !s.turned([one]).isEmpty)
  let label = at(one, "Label"), end = at(one, "End"), around = k.now; func edit() throws -> Step { try s.recorded { _ = try s.settle(s.turned(around: [end])); _ = try s.change([(end, [.opacity(0.3)])]) } }; let changed = try edit()
  k.check("changed in the variant that shows", abs((at(one, "End").p.opacity ?? 1) - 0.3) < 0.001 && s.turned([one]).isEmpty && s.variantLinks(one).count == 1, "\(at(one, "End").p.opacity ?? 1) \(s.turned([one]).count) \(s.variantLinks(one).count)"); k.check("what is selected is still the layer on the page", at(one, "End") === end && at(one, "Label") === label, "\(at(one, "End") === end) \(at(one, "Label") === label)"); _ = s.revert(changed, k.g.archive); Relook.all(s, p); k.check("one undo for both", k.now == around, "\n" + PartsKit.apart(k.now, around))
  _ = try edit(); Relook.all(s, p); try k.again(all); k.check("still as large", size(one) == size(ref), "\(size(one)) \(size(ref))"); _ = try s.change([(at(one, "End"), [.opacity(1)])])
  _ = s.revert(st, k.g.archive); look([:]); k.check("and with its first value again", now(one) == "Size=small", now(one)); _ = was

  // Yes and no, and numbers
  func pair(_ axis: String, _ a: String, _ b: String, _ y: Int) throws -> Node { let q = try s.makeSet([k.make("FRAME", a, (700, y, 30, 30)), k.make("FRAME", b, (760, y, 50, 50))].map { try s.makeComponent([$0]).1 }).1; _ = try s.renameAxis(q.children[0], s.variantGrid(q.children[0])[0].name, to: axis); return q }
  let check = try pair("On", "False", "True", 420), steps = try pair("Step", "1", "2", 520), c = try place(check.children[0].index, 960, 440), n = try place(steps.children[0].index, 960, 540)
  _ = try s.bindVariant([c], "On", to: v[2]); _ = try s.bindVariant([n], "Step", to: v[3]); _ = try m.choose(modes[1], for: sizes, on: [c, n]); Relook.all(s, p); k.check("yes or no", now(c) == "On=True", now(c)); k.check("a number", now(n) == "Step=2", now(n)); try k.again(all)
  // Two properties of one instance: picking one by hand leaves the other one following
  let grid = try s.makeSet([("Grid/S/Red", 700, 620), ("Grid/S/Blue", 760, 620), ("Grid/L/Red", 700, 680), ("Grid/L/Blue", 760, 680)].map { w, x, y in let f = try k.make("FRAME", w, (x, y, w.contains("/S/") ? 20 : 40, 20)); _ = try s.change([(f, [.fill(w.hasSuffix("Red") ? [1, 0, 0] : [0, 0, 1])])]); return try s.makeComponent([f]).1 }).1
  for a in ["Size", "Tone"] { let now = s.variantGrid(grid.children[0]).map(\.name); _ = try s.renameAxis(grid.children[0], now[a == "Size" ? 0 : 1], to: a) }; k.check("two properties from the names", s.title(grid.children[3].index) == "Size=L, Tone=Blue", s.title(grid.children[3].index))
  let both = try m.add([.init("big", .text, [.text("s"), .text("l")]), .init("tone", .text, [.text("red"), .text("blue")]), .init("gone", .text, [.text("blue"), .text("green")])], to: sizes).1, w = try place(grid.children[0].index, 960, 640)
  _ = try s.bindVariant([w], "Size", to: both[0]); _ = try s.bindVariant([w], "Tone", to: both[1]); k.check("two properties follow", s.variantLinks(w).count == 2); try did("a mode for both") { try m.choose(modes[1], for: sizes, on: [w]) }; k.check("the variant with both values", now(w) == "Size=L, Tone=Blue", now(w)); try k.again(all)
  try did("one of them by hand") { try s.swap([w], to: s.variant(w, "Size", "S")!) }; k.check("only that one is let go", s.variantLinks(w).map(\.name) == ["Tone"] && now(w) == "Size=S, Tone=Blue", "\(s.variantLinks(w).map(\.name)) \(now(w))"); _ = try m.choose(modes[0], for: sizes, on: [w]); Relook.all(s, p); k.check("the other goes on", now(w) == "Size=S, Tone=Red", now(w))
  _ = try s.bindVariant([w], "Tone", to: both[2]); k.check("another variable", now(w) == "Size=S, Tone=Blue" && s.variantLink(w, "Tone")?.to == both[2], now(w)); _ = try m.choose(modes[1], for: sizes, on: [w]); Relook.all(s, p); k.check("a value no variant has: it stays, and goes on following", now(w) == "Size=S, Tone=Blue" && s.variantLinks(w).count == 1, now(w)); try k.again(all)
  _ = try s.bindVariant([w], "Size", to: both[0]); k.check("the other one follows although the first can't", now(w) == "Size=L, Tone=Blue" && s.variantLinks(w).count == 2, "\(now(w)) \(s.variantLinks(w).map(\.name))")
  let ink = try m.add([.init("ink", .color, [.color([0, 0, 0, 1]), .color([1, 1, 1, 1])])], to: sizes).1[0]; k.refused("a color can't decide") { _ = try s.bindVariant([c], "On", to: ink) }
  return k.end()
}

/// figtool file.fig followsurvey : how many instances follow a variable to their variant, and whether each shows the one it has in the file.
func followSurvey(_ u: URL) throws {
  let g = try Engine(u), s = g.scene; defer { g.stop() }; var links = 0, copies = 0, turned = 0, known = 0
  for i in s.pages.indices { let page = try s.page(i); s.shown = page; func go(_ n: Node) { if n.p.type == "INSTANCE" { copies += 1; let l = s.variantLinks(n); if !l.isEmpty { links += 1; if l.contains(where: { $0.to != nil }) { known += 1 } } }; for c in n.children { go(c) } }
    go(page); let t = s.turned(page.children); turned += t.count; if !t.isEmpty { print("page \(i): in another variant than the file has", t.prefix(12).map(\.index)) }; withExtendedLifetime(page) {} }
  print("\(copies) instances, \(links) follow a variable, \(known) of them one that is here; \(turned) show another variant than the file has") }
