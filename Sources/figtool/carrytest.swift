import Foundation
import CoreGraphics
import FigCodec

/// Layers pasted into another file: they follow the variables of that file where it has the same ones, and the others can be copied along.
func carryTest(_ t: DevCheck) throws {
  let (g, s, p) = try t.open("carry"); defer { g.stop() }; let m = s.modes; var base: GUID = 0, theme: GUID = 0, ink: GUID = 0, back: GUID = 0, gap: GUID = 0, size: GUID = 0, spare: GUID = 0
  _ = try s.recorded {
    base = try m.addSet("Base", modes: ["Value"]).1; theme = try m.addSet("Theme", modes: ["Light", "Dark"]).1
    ink = try m.add([.init("ink", .color, [.color([0, 0, 1, 1])], note: "For words")], to: base).1[0]
    let l = try m.add([.init("back", .color, [.link(ink), .color([0, 0, 0, 0.5])]), .init("gap", .number, [.number(8), .number(20)]), .init("type/size", .number, [.number(14), .number(18)]), .init("unused", .number, [.number(1), .number(2)])], to: theme).1; back = l[0]; gap = l[1]; size = l[2]; spare = l[3] }
  let light = m.modes(of: theme)[0].id, dark = m.modes(of: theme)[1].id
  // A card in a dark frame, a text, a gradient, a shadow, and a copy of a component
  let part = try t.make(s, "FRAME", "Dot", 0, 900, 40, 40, in: p); _ = try s.change([(part, [.paint(.fills, .follow(0, back))])]); _ = try s.bind([part], Bound.radius, to: gap); let main = try s.makeComponent([part]).1
  let night = try t.make(s, "FRAME", "Night", 0, 0, 600, 600, in: p); _ = try m.choose(dark, for: theme, on: [night]); let card = try t.make(s, "FRAME", "Card", 20, 20, 300, 300, in: night); _ = try s.change([(card, [.paint(.fills, .follow(0, back))])]); _ = try s.bind([card], Bound.radius, to: gap)
  var words: Node!, fade: Node!; _ = try s.recorded { var x = TextModel(); x.base.size = 10; x.autoSize = 1; x.replace(0..<0, with: "Hello", style: 0); words = try s.createText(x, in: card, at: CGPoint(x: 20, y: 20)) }; _ = try s.bind([words], Bound.fontSize, to: size); _ = try s.change([(words, [.paint(.fills, .follow(0, ink))])])
  fade = try t.make(s, "ROUNDED_RECTANGLE", "Fade", 20, 80, 100, 50, in: card); _ = try s.change([(fade, [.paint(.fills, .kind(0, 1))])]); _ = try s.change([(fade, [.paint(.fills, .followStop(0, 0, back)), .effect(.add(0))])]); _ = try s.change([(fade, [.effect(.follow(0, ink))])]); let copy = try s.placeCopy(of: main.index, in: card, at: CGPoint(x: 220, y: 220)).1
  func color(_ n: Node, _ q: PaintList = .fills) -> [CGFloat] { let l = (q == .fills ? n.p.fills : n.p.strokes) ?? []; guard let f = l.first else { return [] }; return (f.color.prefix(3) + [f.color[3] * f.opacity]).map { ($0 * 100).rounded() / 100 } }
  func kid(_ n: Node, _ name: String) -> Node { n.children.first { $0.p.name == name } ?? n }
  func pack(_ l: [Node]) throws -> Parcel { try s.parcel(s.copied(l), g.archive) }

  // MARK: A file without any of them
  let (h, o, q) = try t.open("carry 2"); defer { h.stop() }; var c = try pack([card]); let empty = o.doc.edits; var (st, l) = try o.paste(c, into: q, above: nil, h.archive) { $0 }; var n = l[0]
  t.check("looks as it did where it was", color(n) == [0, 0, 0, 0.5], "\(color(n))"); t.check("its number too", n.p.radii?.first == 20, "\(n.p.radii ?? [])"); let set = try o.textModel(kid(n, "Hello")).base.size; t.check("and its words", set == 18, "\(set)")
  let dot = kid(n, "Dot"); t.check("the copy looks as it did there, not like its component", color(dot) == [0, 0, 0, 0.5] && dot.p.radii?.first == 20, "\(color(dot)) \(dot.p.radii ?? [])")
  t.check("nothing is followed", o.bindings(n).isEmpty && n.p.fills?.first?.colorLink == nil && kid(n, "Fade").p.effects?.first?.colorLink == nil && kid(n, "Fade").p.fills?.first?.link(stop: 0) == nil); t.check("the start of the gradient", (kid(n, "Fade").p.fills?.first?.stops.first?.0 ?? []).prefix(4).map { ($0 * 100).rounded() / 100 } == [0, 0, 0, 0.5], "\(kid(n, "Fade").p.fills?.first?.stops.first?.0 ?? [])")
  guard let lost = c.takeUnlinked() else { t.check("it says what is missing", false); return }; t.check("only once", c.takeUnlinked() == nil); t.check("no variables were added", o.modes.groups(items: true).isEmpty)

  // A text with a style of this file only: it arrives with the letters of the style, whatever older ones are stored beside it
  do { var one: Node!; _ = try s.recorded { var x = TextModel(); x.base.size = 16; x.autoSize = 1; x.replace(0..<0, with: "Styled", style: 0); one = try s.createText(x, in: p, at: CGPoint(x: 700, y: 20)) }; _ = try s.newStyle("Body", from: one, .text); try s.outdate(one, size: 30); t.check("shown as the style says", try s.textModel(one).base.size == 16)
    let (h2, o2, q2) = try t.open("carry 3"); defer { h2.stop() }; let got = try o2.paste(pack([one]), into: q2, above: nil, h2.archive) { $0 }.1[0]; let z = try o2.textModel(got).base.size; t.check("and so in the other file", z == 16, "\(z)"); _ = try s.delete([one]) }

  // MARK: Copying them along
  let before = o.doc.edits, r = try o.adopt([lost], h.archive); func sets(_ o: Scene) -> [Modes.Group] { o.modes.groups(items: true) }
  t.check("two new collections", sets(o).map(\.name) == ["Base", "Theme"] && r.sets.count == 2, "\(sets(o).map(\.name))"); t.check("only what is used, and what that follows", sets(o).map { $0.items.map(\.name) } == [["ink"], ["back", "gap", "type/size"]] && r.variables == 4, "\(sets(o).map { $0.items.map(\.name) })"); t.check("with their modes", sets(o).last?.modes.map(\.name) == ["Light", "Dark"]); t.check("and notes", sets(o).first?.items.first?.note == "For words")
  func id(_ o: Scene, _ n: String) -> GUID? { sets(o).flatMap(\.items).first { $0.name == n }?.id }
  t.check("the layers follow them", n.p.fills?.first?.colorLink == id(o, "back") && Set(o.bindings(n).values) == [id(o, "gap")!] && kid(n, "Fade").p.fills?.first?.link(stop: 0) == id(o, "back") && kid(n, "Fade").p.effects?.first?.colorLink == id(o, "ink"), "\(o.bindings(n)) \(String(describing: n.p.fills?.first?.colorLink))"); t.check("words too", o.bindings(kid(n, "Hello"))[32] == id(o, "type/size") && kid(n, "Hello").p.fills?.first?.colorLink == id(o, "ink"))
  Relook.all(o, q); n = q.children[0]; t.check("outside the dark frame they are light", color(n) == [0, 0, 1, 1] && n.p.radii?.first == 8, "\(color(n)) \(n.p.radii ?? [])"); t.check("the copy as well", color(kid(n, "Dot")) == [0, 0, 1, 1] && kid(n, "Dot").p.radii?.first == 8, "\(color(kid(n, "Dot"))) \(kid(n, "Dot").p.radii ?? [])")
  let two = o.modes.modes(of: r.sets.last!)[1].id; _ = try o.recorded { _ = try o.modes.choose(two, for: r.sets.last!, on: [n]) }; Relook.all(o, q); n = q.children[0]; t.check("and dark when told to", color(n) == [0, 0, 0, 0.5] && n.p.radii?.first == 20 && color(kid(n, "Dot")) == [0, 0, 0, 0.5], "\(color(n)) \(n.p.radii ?? []) \(color(kid(n, "Dot")))")
  let e = try t.again(h, "carry 2"), x = try e.scene.page(0).children[0]; Relook.all(e.scene, try e.scene.page(0)); t.check("all of it is saved", sets(e.scene).map { $0.items.count } == [1, 3] && Set(e.scene.bindings(x).values).count == 1 && x.p.fills?.first?.colorLink == id(e.scene, "back")); e.stop()
  let (h3, o3, q3) = try t.open("carry 3"); defer { h3.stop() }; _ = try o3.paste(c, into: q3, above: nil, h3.archive) { $0 }; let mine = o3.doc.edits, a = try o3.adopt([c.takeUnlinked()!], h3.archive), done = o3.doc.edits, b = o3.revert(a.step, h3.archive)
  t.check("one undo takes all of that back", Set(o3.doc.edits.filter { !$0.value.isEmpty }.keys) == Set(mine.filter { !$0.value.isEmpty }.keys) && mine.allSatisfy { o3.doc.edits[$0.key] == $0.value }); t.check("the look too", color(q3.children[0]) == [0, 0, 0, 0.5] && q3.children[0].p.fills?.first?.colorLink == nil); _ = o3.revert(b, h3.archive); t.check("and again", done.allSatisfy { o3.doc.edits[$0.key] == $0.value }); _ = (before, empty)

  // MARK: A file that has them, with other values
  let (h4, o4, q4) = try t.open("carry 4"); defer { h4.stop() }; let m4 = o4.modes; var there: [GUID] = []
  _ = try o4.recorded { let a = try m4.addSet("Theme", modes: ["Dark", "Light"]).1, b = try m4.addSet("Base", modes: ["Value"]).1; let i = try m4.add([.init("ink", .color, [.color([0, 1, 0, 1])])], to: b).1[0]; there = try m4.add([.init("back", .color, [.color([1, 0, 0, 1]), .link(i)]), .init("gap", .number, [.number(3), .number(5)]), .init("type/size", .number, [.number(30), .number(40)])], to: a).1 + [i] }
  c = try pack([card]); (st, l) = try o4.paste(c, into: q4, above: nil, h4.archive) { $0 }; n = l[0]; t.check("nothing is missing", c.takeUnlinked() == nil); t.check("its own collections stay the only ones", m4.groups(items: true).count == 2, "\(m4.groups(items: true).map(\.name))")
  t.check("follows what is here", n.p.fills?.first?.colorLink == there[0] && Set(o4.bindings(n).values) == [there[1]] && o4.bindings(kid(n, "Hello"))[32] == there[2] && kid(n, "Hello").p.fills?.first?.colorLink == there[3])
  t.check("with the values from here", color(n) == [1, 0, 0, 1] && n.p.radii?.first == 3, "\(color(n)) \(n.p.radii ?? [])"); t.check("words set again", abs((kid(n, "Hello").p.size?.height ?? 0) - 36) < 3, "\(kid(n, "Hello").p.size?.height ?? 0)"); t.check("the shadow", kid(n, "Fade").p.effects?.first?.color.prefix(3).map { $0 } == [0, 1, 0], "\(kid(n, "Fade").p.effects?.first?.color ?? [])")
  t.check("the gradient", (kid(n, "Fade").p.fills?.first?.stops.first?.0 ?? []) == [1, 0, 0, 1], "\(kid(n, "Fade").p.fills?.first?.stops.first?.0 ?? [])"); t.check("the copy", color(kid(n, "Dot")) == [1, 0, 0, 1], "\(color(kid(n, "Dot")))"); let f = try t.again(h4, "carry 4"), y = try f.scene.page(0); Relook.all(f.scene, y); t.check("the same when opened again", color(y.children[0]) == [1, 0, 0, 1] && y.children[0].p.radii?.first == 3); f.stop()
  _ = o4.revert(st, h4.archive); t.check("undo", q4.children.isEmpty)
  // The frame with its mode: found by name, though it is another place in the list
  c = try pack([night]); (st, l) = try o4.paste(c, into: q4, above: nil, h4.archive) { $0 }; Relook.all(o4, q4); n = q4.children[0]; t.check("the mode comes along", m4.own(n) == [m4.groups(items: false).first { $0.name == "Theme" }!.id: m4.modes(of: m4.groups(items: false).first { $0.name == "Theme" }!.id)[0].id], "\(m4.own(n))"); t.check("and is in force", color(kid(n, "Card")) == [1, 0, 0, 1] && color(kid(kid(n, "Card"), "Dot")) == [1, 0, 0, 1])

  // MARK: Some of them
  let (h5, o5, q5) = try t.open("carry 5"); defer { h5.stop() }; _ = try o5.recorded { let b = try o5.modes.addSet("Base", modes: ["Value"]).1; _ = try o5.modes.add([.init("ink", .color, [.color([0, 1, 0, 1])])], to: b); let z = try o5.modes.addSet("Theme", modes: ["Light"]).1; _ = try o5.modes.add([.init("gap", .color, [.color([1, 1, 0, 1])])], to: z) }
  c = try pack([card]); (st, l) = try o5.paste(c, into: q5, above: nil, h5.archive) { $0 }; n = l[0]; t.check("one of the same name but another kind isn't it", o5.bindings(n).isEmpty); t.check("what is here is followed", kid(n, "Hello").p.fills?.first?.colorLink == id(o5, "ink") && kid(n, "Fade").p.effects?.first?.color.prefix(3).map { $0 } == [0, 1, 0]); let gone = c.takeUnlinked(); t.check("the rest is missing", gone != nil)
  // Changed in the meantime: that stays. A second paste gets the same variables
  _ = try o5.change([(n, [.paint(.fills, .color(0, [1, 0, 1]))])]); let (_, l2) = try o5.paste(c, into: q5, above: nil, h5.archive) { $0.concatenating(CGAffineTransform(translationX: 400, y: 0)) }, both = [gone, c.takeUnlinked()].compactMap { $0 }; let ad = try o5.adopt(both, h5.archive)
  t.check("three were missing", ad.variables == 3 && sets(o5).count == 3, "\(ad.variables) \(sets(o5).map(\.name))"); t.check("a color of its own stays", n.p.fills?.first?.colorLink == nil && Array(color(n).prefix(3)) == [1, 0, 1], "\(color(n))"); t.check("the rest follows", o5.bindings(n).values.first == sets(o5).last?.items.first { $0.name == "gap" }?.id && l2[0].p.fills?.first?.colorLink == id(o5, "back")); t.check("the new one leads to the one that was here", m5(o5, "back") == .link(id(o5, "ink")!), "\(String(describing: m5(o5, "back")))")
  t.check("nothing is left to do", try o5.adopt(both, h5.archive).variables == 0)

  // MARK: A value that was changed here first
  _ = try m.assign(.number(33), to: gap, mode: light); let single = try t.make(s, "FRAME", "Single", 2000, 0, in: p); _ = try s.bind([single], Bound.radius, to: gap); _ = try m.assign(.number(44), to: gap, mode: light); let (h6, o6, q6) = try t.open("carry 6"); defer { h6.stop() }; let w = try o6.paste(pack([single]), into: q6, above: nil, h6.archive) { $0 }.1[0]; t.check("what it shows, not what is stored", w.p.radii?.first == 44, "\(w.p.radii ?? [])")
  _ = (light, spare, copy, fade)
  try t.again(g, "carry").stop()     // a file to try by hand
}
private func m5(_ s: Scene, _ n: String) -> Modes.Value? { s.modes.groups(items: true).flatMap(\.items).first { $0.name == n }.flatMap { $0.values.first ?? nil } }
