import Foundation
import CoreGraphics
import FigCodec

/// A component tried out beside the file: what can be chosen, what it does to the picture, and that the file never hears of it.
func tryoutTest(_ t: DevCheck) throws {
  let (g, s, p) = try t.open("try"); defer { g.stop() }; let m = s.modes; func pixels(_ i: CGImage?) -> Data? { i?.dataProvider?.data.map { $0 as Data } }
  // Two sets that matter, one by way of the other, and one that nothing uses
  var base: GUID = 0, theme: GUID = 0, spare: GUID = 0, ink: GUID = 0, back: GUID = 0
  _ = try s.recorded {
    base = try m.addSet("Brand", modes: ["One", "Two"]).1; theme = try m.addSet("Theme", modes: ["Light", "Dark"]).1; spare = try m.addSet("Spare", modes: ["A", "B"]).1; _ = try m.add([.init("Nothing", .color, [.color([1, 0, 0, 1]), .color([0, 1, 0, 1])])], to: spare)
    ink = try m.add([.init("Ink", .color, [.color([0, 0, 1, 1]), .color([1, 0, 1, 1])])], to: base).1[0]; back = try m.add([.init("Back", .color, [.link(ink), .color([0, 0, 0, 1])])], to: theme).1[0] }
  // Two icons, a button with everything a component can have, and a card with a button that shows its properties outside
  let dot = try s.makeComponent([t.make(s, "FRAME", "Dot", 0, 300, 16, 16, in: p)]).1, bar = try s.makeComponent([t.make(s, "FRAME", "Bar", 40, 300, 16, 16, in: p)]).1; _ = try s.change([(bar, [.paint(.fills, .color(0, [1, 0, 0]))])])
  let plate = try t.make(s, "FRAME", "Button", 0, 0, 200, 60, in: p); _ = try s.change([(plate, [.paint(.fills, .follow(0, back))])]); var words: Node!, icon: Node!
  _ = try s.recorded { var x = TextModel(); x.base.size = 14; x.autoSize = 1; x.replace(0..<0, with: "Send", style: 0); words = try s.createText(x, in: plate, at: CGPoint(x: 40, y: 20)); icon = try s.placeCopy(of: dot.index, in: plate, at: CGPoint(x: 20, y: 30)).1 }
  let one = try s.makeComponent([plate]).1; _ = try s.makeProperty(words, .text, name: "Label"); _ = try s.makeProperty(icon, .visible, name: "Has icon"); _ = try s.makeProperty(icon, .component, name: "Icon")
  let two = try s.addVariant(one).1; guard let set = two.parent, s.isVariantSet(set) else { t.check("a set", false); return }; let axis = s.variantGrid(set)[0]; _ = try s.change([(two, [.opacity(0.4)])])
  let sheet = try t.make(s, "FRAME", "Card", 0, 700, 300, 200, in: p), within = try s.placeCopy(of: one.index, in: sheet, at: CGPoint(x: 150, y: 750)).1, card = try s.makeComponent([sheet]).1; _ = within
  if let k = card.children.first(where: { $0.p.type == "INSTANCE" }) { _ = try s.expose(k, true) }
  // An instance in a dark frame, with words of its own
  let night = try t.make(s, "FRAME", "Night", 500, 0, 400, 300, in: p); _ = try m.choose(m.modes(of: theme)[1].id, for: theme, on: [night]); let copy = try s.placeCopy(of: one.index, in: night, at: CGPoint(x: 700, y: 100)).1
  let label = s.properties(copy).first { $0.name == "Label" }!; _ = try s.setProperty(copy, label.id, .text("Buy now"))

  let edits = s.doc.edits, total = s.heads.count, pages = s.pages; let x = try Tryout(s, g.archive, copy); try x.open(); let big = CGSize(width: 600, height: 400); var seen = x.picture(in: big, 1), own = x.parts()[0]
  func value(_ n: String, _ k: Int = 0) -> Scene.Value? { x.parts()[k].properties.first { $0.name == n }?.value }; func id(_ n: String) -> GUID { own.properties.first { $0.name == n }!.id }
  /// Does something and tells whether it can be seen.
  func shows(_ c: Tryout.Change) throws -> Bool { let old = pixels(seen); try x.apply(c); seen = x.picture(in: big, 1); return pixels(seen) != nil && pixels(seen) != old }
  t.check("starts as the instance is", value("Label") == .text("Buy now") && value("Has icon") == .bool(true) && value("Icon") == .component(dot.index) && x.name == "Button", "\(own.properties)"); t.check("its variants", own.axes.map(\.name) == [axis.name] && own.axes[0].values == axis.values && own.axes[0].now == axis.values[0]); t.check("drawn", seen != nil && seen!.width >= 390 && seen!.width <= 410, "\(seen?.width ?? 0)")
  t.check("only the sets it uses", x.choices().map(\.name) == ["Brand", "Theme"], "\(x.choices().map(\.name))"); t.check("with the modes around it", x.choices().first { $0.set == theme }?.now == m.modes(of: theme)[1].id && x.choices().first { $0.set == base }?.now == m.modes(of: base)[0].id)
  t.check("other words", try shows(.property([], id("Label"), .text("Cancel")))); t.check("they stay", value("Label") == .text("Cancel")); t.check("another component", try shows(.property([], id("Icon"), .component(bar.index)))); t.check("nothing there", try shows(.property([], id("Has icon"), .bool(false))) && value("Has icon") == .bool(false)); _ = try shows(.property([], id("Has icon"), .bool(true)))
  t.check("another variant", try shows(.variant([], axis.name, axis.values[1]))); own = x.parts()[0]; t.check("with the same words and icon", own.axes[0].now == axis.values[1] && value("Label") == .text("Cancel") && value("Icon") == .component(bar.index), "\(own.properties)")
  t.check("another mode", try shows(.mode(theme, m.modes(of: theme)[0].id))); t.check("and one behind it", try shows(.mode(base, m.modes(of: base)[1].id))); t.check("they are in force", x.choices().allSatisfy { c in c.now == m.modes(of: c.set)[c.set == theme ? 0 : 1].id })
  t.refused("a component that isn't there") { try x.apply(.property([], id("Icon"), .component(s.heads.count + 40))) }; t.refused("a layer that isn't a component") { try x.apply(.property([], id("Icon"), .component(night.index))) }; t.refused("a value that isn't there") { try x.apply(.variant([], axis.name, "No")) }; t.check("what failed isn't kept", x.changes.count == 7, "\(x.changes.count)")
  t.check("the file never hears of it", s.doc.edits == edits && s.heads.count == total && s.pages == pages && s.properties(copy).first { $0.name == "Label" }?.value == .text("Buy now") && copy.p.opacity == 1)

  // The main component, a set, an instance in an instance, and one whose properties are shown outside
  let a = try Tryout(s, g.archive, two); try a.open(); t.check("a variant", a.parts()[0].axes[0].now == axis.values[1] && a.parts()[0].properties.first { $0.name == "Label" }?.value == .text("Send")); let b = try Tryout(s, g.archive, set); try b.open(); t.check("a set shows its first", b.parts()[0].axes[0].now == axis.values[0])
  let held = try s.placeCopy(of: card.index, in: p, at: CGPoint(x: 1200, y: 100)).1, inner = held.children.first { $0.p.type == "INSTANCE" }!; _ = try s.setProperty(inner, label.id, .text("Inside")); let c = try Tryout(s, g.archive, inner); try c.open(); t.check("one inside another", c.parts()[0].properties.first { $0.name == "Label" }?.value == .text("Inside") && c.name == "Button")
  let d = try Tryout(s, g.archive, held); try d.open(); t.check("properties shown outside", d.parts().count == 1 && !d.parts()[0].path.isEmpty && d.parts()[0].name == "Button", "\(d.parts().map(\.name))"); let way = d.parts()[0].path, old = pixels(d.picture(in: big, 1)); try d.apply(.property(way, label.id, .text("Outside"))); try d.apply(.variant(way, axis.name, axis.values[1])); t.check("they can be tried", d.parts()[0].properties.first { $0.name == "Label" }?.value == .text("Outside") && d.parts()[0].axes[0].now == axis.values[1] && pixels(d.picture(in: big, 1)) != old)
  t.refused("a frame") { _ = try Tryout(s, g.archive, night) }; let dotty = try Tryout(s, g.archive, dot); try dotty.open(); t.check("one without properties", dotty.parts().isEmpty && dotty.choices().isEmpty && dotty.picture(in: big, 2)?.width == 64, "\(dotty.picture(in: big, 2)?.width ?? 0)")
  // Two at once don't meet
  let q1 = try Tryout(s, g.archive, copy), q2 = try Tryout(s, g.archive, copy); try q1.open(); try q2.open(); try q1.apply(.property([], label.id, .text("First"))); t.check("two at once", q2.parts()[0].properties.first { $0.name == "Label" }?.value == .text("Buy now"))

  // What was tried, on the canvas: one step
  let there = s.doc.edits, (st, made) = try s.place(d.main, tried: d.changes, in: p, at: CGPoint(x: 1200, y: 600)); t.check("placed as it was tried", s.exposed(made).first.map { k in s.properties(k).first { $0.name == "Label" }?.value == .text("Outside") && s.variantAxes(k)[0].now == axis.values[1] } == true)
  let e = try t.again(g, "try"); t.check("opened again", node(e, s.guid(of: made.index)).map { k in e.scene.exposed(k).first.map { e.scene.properties($0).first { $0.name == "Label" }?.value == .text("Outside") } == true } == true); e.stop(); _ = s.revert(st, g.archive); t.check("one undo", s.doc.edits.filter { !$0.value.isEmpty } == there.filter { !$0.value.isEmpty } && !p.children.contains { $0 === made })
}
