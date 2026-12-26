import CoreGraphics
import Foundation
import FigCodec

/// figtool folder actiontest [actions.fig] : what Figma's help says about triggers and actions, planted once each. `actions.fig` says where the design goes, to play it with real pointer events.
func actionTest(_ dir: URL, _ keep: URL?) throws -> Bool {
  let k = try PartsKit("actiontest", dir), s = k.s, p = k.p, m = s.modes
  func shell(_ n: String, _ r: (Int, Int, Int, Int), _ c: [CGFloat] = [1, 1, 1]) throws -> Node { let f = try k.make("FRAME", n, r); _ = try s.change([(f, [.fill(c)])]); return f }
  func box(_ n: String, _ r: (Int, Int, Int, Int), in q: Node, _ c: [CGFloat] = [0.7, 0.8, 0.95]) throws -> Node { let b = try k.make("ROUNDED_RECTANGLE", n, r, in: q); _ = try s.change([(b, [.fill(c)])]); return b }
  func at(_ n: Node, _ way: String...) -> Node { way.reduce(n) { q, w in q.children.first { $0.p.name == w }! } }
  func does(_ k: Link.Kind, _ t: Node? = nil, move: String = "INSTANT_TRANSITION", time: Double = 0, offset: CGPoint? = nil) -> Link.Action { var a = Link.Action(kind: k, target: t?.index); a.move = move; a.time = time; a.offset = offset; return a }
  /// Through the changes the app itself makes.
  @discardableResult func link(_ n: Node, _ e: Link.Event = .click, wait: Double = 0, keys: [Int] = [], _ l: Link.Action...) throws -> Data {
    let id = try s.changeLink(n, nil, .add(l[0])).id; if e != .click { _ = try s.changeLink(n, id, .when(e, wait: wait, keys: keys)) }; for (i, a) in l.enumerated().dropFirst() { _ = try s.changeLink(n, id, .step(i, a)) }; return id }
  func add(_ n: Node, _ e: Link.Event, _ d: [Data], wait: Double = 0) throws { _ = try s.plant(n, e, wait: wait, does: d) }

  func of(_ name: String, _ a: Modes.Value...) -> Modes.Value { .formula(.of(name, a)) }
  let set = try m.addSet("Numbers").1, v = try m.add([.init("count", .number, [.number(0)]), .init("outside", .number, [.number(0)])], to: set).1, more = try s.planted(set: v[0], of("ADDITION", .link(v[0]), .number(1))), out = try s.planted(set: v[1], of("ADDITION", .link(v[1]), .number(1)))

  // The button of the course "Design an interactive button component" (20953528101783): hover, pressed and saved.
  func look(_ n: String, _ y: Int, _ c: [CGFloat]) throws -> Node { try s.makeComponent([shell(n, (900, y, 100, 40), c)]).1 }
  let faces = try [look("Default Unsaved", 0, [0.87, 0.69, 0.98]), look("Hover Unsaved", 60, [0.94, 0.85, 1]), look("Pressed Unsaved", 120, [0.77, 0.56, 0.9]), look("Default Saved", 180, [0.6, 0.9, 0.6]), look("Hover Saved", 240, [0.8, 1, 0.8]), look("Pressed Saved", 300, [0.4, 0.7, 0.4])], button = try s.makeSet(faces).1, f = button.children
  for i in [0, 3] { try link(f[i], .hover, does(.state, f[i + 1], move: "SMART_ANIMATE", time: 0.15)); try link(f[i + 1], .down, does(.state, f[i + 2], move: "SMART_ANIMATE", time: 0.15)); try link(f[i + 2], .leave, does(.state, f[i], move: "SMART_ANIMATE", time: 0.15)); try link(f[i + 2], .up, does(.state, f[3 - i], move: "SMART_ANIMATE", time: 0.15)) }
  let card = try s.makeComponent([shell("Card", (900, 400, 160, 80), [0.95, 0.95, 0.95])]).1; _ = try s.change([(try s.placeCopy(of: f[0].index, in: card, at: CGPoint(x: 980, y: 440)).1, [.rename("Inner")])])
  // One that lights up while it is pressed.
  let lamp = try s.makeSet([look("Rest", 520, [0.8, 0.8, 0.8]), look("Held", 580, [1, 0.6, 0.2])]).1; try link(lamp.children[0], .press, does(.state, lamp.children[1]))

  let a = try shell("A", (0, 0, 400, 600)), b = try shell("B", (450, 0, 400, 600), [0.9, 1, 0.9]), c = try shell("C", (0, 650, 400, 600), [1, 0.9, 0.9]); _ = try s.changePlay(a, .start("Start"))
  _ = try s.bind([k.words("0", "Count", in: a, at: CGPoint(x: 340, y: 570))], [11], to: v[0]); _ = try s.bind([k.words("0", "Outside count", in: a, at: CGPoint(x: 370, y: 570))], [11], to: v[1])
  let tip = try shell("Tip", (1200, 0, 80, 30), [1, 1, 0.7]), big = try shell("Big", (1200, 60, 360, 560), [0.9, 0.9, 1]), menu = try shell("Menu", (1600, 0, 100, 80), [0.95, 0.95, 0.95]), first = try shell("First", (1750, 0, 200, 100), [1, 0.9, 0.8]), second = try shell("Second", (1750, 150, 160, 60), [0.8, 1, 0.9])
  _ = try s.changePlay(tip, .place(7)); _ = try s.changePlay(menu, .place(7)); _ = try s.changePlay(big, .veil([0, 0, 0, 0.3])); _ = try s.changePlay(first, .place(5)); _ = try s.changePlay(first, .veil([0, 0, 0, 0.4])); _ = try s.changePlay(first, .closesOutside(true))
  func row(_ n: String, _ i: Int, in q: Node? = nil) throws -> Node { try box(n, (10 + i % 5 * 78, 10 + i / 5 * 50, 70, 40), in: q ?? a) }

  try link(row("Hover go", 0), .hover, does(.go, b)); try link(row("Press go", 1), .press, does(.go, b)); try link(row("Hover over", 2), .hover, does(.over, tip, offset: CGPoint(x: 0, y: 44))); try link(row("Press over", 3), .press, does(.over, tip, offset: CGPoint(x: 0, y: 44))); try link(row("Hover big", 4), .hover, does(.over, big))
  try link(row("Head", 5), .down, does(.over, menu, offset: CGPoint(x: 0, y: 42))); try link(box("Item", (10, 10, 80, 24), in: menu), .up, does(.go, c)); try link(row("Swap", 6), .click, does(.over, first)); try link(box("Next", (10, 10, 60, 30), in: first), .click, does(.swap, second, move: "DISSOLVE", time: 0.4)); try link(box("Smart next", (100, 10, 60, 30), in: first), .click, does(.swap, second, move: "SMART_ANIMATE", time: 0.4))
  try link(row("Pull", 7), .drag, does(.go, b, move: "PUSH_FROM_RIGHT", time: 0.4)); try link(row("Long", 8), .click, does(.go, b, move: "DISSOLVE", time: 5))
  let d = try shell("D", (450, 650, 400, 600)); _ = try s.bind([k.words("0", "Count", in: d, at: CGPoint(x: 340, y: 570))], [11], to: v[0]); _ = try s.bind([k.words("0", "Outside count", in: d, at: CGPoint(x: 370, y: 570))], [11], to: v[1]); try add(row("In", 0, in: d), .mouseIn, [more]); try add(row("Out", 1, in: d), .mouseOut, [out]); try link(row("To D", 9), .click, does(.go, d))
  try link(row("Hover down", 11), .hover, does(.scroll, box("Low", (150, 540, 60, 30), in: a), move: "SMART_ANIMATE", time: 0.1)); let both = try s.placeCopy(of: lamp.children[0].index, in: a, at: CGPoint(x: 230, y: 130)).1; _ = try s.change([(both, [.rename("Lamp")])]); try add(both, .down, [more])
  _ = try s.change([(try s.placeCopy(of: f[0].index, in: a, at: CGPoint(x: 80, y: 240)).1, [.rename("Save")])]); _ = try s.change([(try s.placeCopy(of: card.index, in: a, at: CGPoint(x: 280, y: 240)).1, [.rename("In a card")])])
  // On drag: a slider, a switch as a whole, a screen that is swiped either way, a sheet from below, and one that fades.
  func slider(_ n: String, _ y: Int, _ x: Int) throws -> Node { let f = try shell(n, (900, y, 120, 30), [0.85, 0.85, 0.85]); _ = try box("Knob", (x, 3, 24, 24), in: f, [0.2, 0.4, 0.9]); return try s.makeComponent([f]).1 }
  let slides = try s.makeSet([slider("Low", 700, 3), slider("High", 740, 93)]).1; try link(at(slides.children[0], "Knob"), .drag, does(.state, slides.children[1], move: "SMART_ANIMATE", time: 0.3)); try link(at(slides.children[1], "Knob"), .drag, does(.state, slides.children[0], move: "SMART_ANIMATE", time: 0.3))
  let slide = try s.placeCopy(of: slides.children[0].index, in: a, at: CGPoint(x: 80, y: 440)).1; _ = try s.change([(slide, [.rename("Slider")])])
  let e1 = try shell("E 1", (900, 850, 400, 300)), e2 = try shell("E 2", (1350, 850, 400, 300)); _ = try box("Ball", (20, 100, 60, 60), in: e1, [1, 0.4, 0.2]); _ = try box("Ball", (300, 100, 60, 60), in: e2, [1, 0.4, 0.2]); try link(e1, .drag, does(.go, e2, move: "SMART_ANIMATE", time: 0.4)); try link(row("To E", 14), .click, does(.go, e1))
  let sheet = try shell("Sheet", (1800, 850, 400, 200), [0.8, 0.9, 1]); _ = try s.changePlay(sheet, .place(5)); try link(box("Up", (220, 420, 70, 40), in: a), .drag, does(.over, sheet, move: "MOVE_FROM_BOTTOM", time: 0.3)); try link(box("Fade", (300, 420, 70, 40), in: a), .drag, does(.go, c, move: "DISSOLVE", time: 0.3))
  try link(at(a, "Pull"), .drag, does(.go, c, move: "PUSH_FROM_LEFT", time: 0.4))
  // A small button in a larger one: each trigger finds the nearest layer that has it.
  let outer = try k.make("FRAME", "Outer", (10, 320, 180, 80), in: a); _ = try s.change([(outer, [.fill([0.9, 0.9, 0.8])])]); try add(outer, .press, [more]); try add(box("Core", (20, 20, 60, 40), in: outer), .down, [more])
  try link(row("Back", 0, in: b), .click, does(.back)); try link(row("On", 1, in: b), .click, does(.go, c)); try link(row("Back", 0, in: c), .click, does(.back))
  // Several actions, one after the other: https://help.figma.com/hc/en-us/articles/15253220891799 (Reorder actions, Animation order, Conditionals)
  let order = try shell("Order", (2300, 0, 400, 600)); _ = try s.bind([k.words("0", "Count", in: order, at: CGPoint(x: 340, y: 570))], [11], to: v[0]); _ = try s.bind([k.words("0", "Outside count", in: order, at: CGPoint(x: 370, y: 570))], [11], to: v[1])
  func number(_ i: Int, _ x: Double) throws -> Data { try s.planted(set: v[i], .number(x)) }; func when(_ f: String, _ x: Double, _ yes: [Data], _ no: [Data] = []) throws -> Data { try s.planted(when: [(of(f, .link(v[0]), .number(x)), yes)] + (no.isEmpty ? [] : [(nil, no)])) }
  func to(_ n: Node, _ t: Double = 0) throws -> Data { try s.planted(.go, n.index, move: t > 0 ? "DISSOLVE" : "INSTANT_TRANSITION", time: t) }; func over(_ n: Node, _ t: Double = 0) throws -> Data { try s.planted(.over, n.index, move: t > 0 ? "DISSOLVE" : "INSTANT_TRANSITION", time: t) }
  let lists: [(String, [Data])] = try [("Set then if", [number(0, 2), when("EQUALS", 2, [to(c)])]), ("If then set", [when("EQUALS", 2, [to(c)]), number(0, 2)]), ("Else", [when("GREATER_THAN", 10, [to(b)], [over(big), more]), out]), ("Middle", [to(b), more, over(big)]), ("Last", [more, more, to(b)]),
    ("Nested", [when("EQUALS", 0, [number(0, 5), when("EQUALS", 5, [number(1, 9)], [number(1, 1)])]), out]), ("Two screens", [to(b), to(c)]), ("Slow", [over(big, 0.5), more, to(b, 0.5), out]), ("No else", [when("GREATER_THAN", 10, [to(b)]), more])]
  for (i, x) in lists.enumerated() { try add(row(x.0, i, in: order), .click, x.1) }
  // What a drag that is let go of too early must not leave behind: here a state, there everything put back.
  let near = try shell("Near", (2750, 0, 400, 600)), next = try shell("Next", (3200, 0, 400, 600)); for f in [near, next] { _ = try s.change([(try s.placeCopy(of: slides.children[0].index, in: f, at: CGPoint(x: f === near ? 2830 : 3280, y: 440)).1, [.rename("Slider")])]); _ = try s.change([(try s.placeCopy(of: faces[0].index, in: f, at: CGPoint(x: f === near ? 2830 : 3280, y: 240)).1, [.rename("Save")])]) }
  var wipe = does(.go, next, move: "PUSH_FROM_RIGHT", time: 0.4); wipe.resetsStates = true; wipe.resetsPlaces = true; try link(box("Wipe", (200, 20, 100, 60), in: near), .drag, wipe); try link(box("Go on", (20, 20, 100, 60), in: near), .click, does(.go, next)); try link(box("Return", (20, 20, 100, 60), in: next), .click, does(.go, near))
  // Another frame over the screen, only while the pointer is there.
  let peek = try box("Peek", (10, 60, 40, 30), in: first); try link(peek, .hover, does(.swap, tip))
  if let keep { try? FileManager.default.removeItem(at: keep); try s.export(from: k.g.archive, to: keep, changes: s.doc.changes) }
  k.check("planted", s.flows(0).count == 1 && s.linkItems(at(a, "Hover go")).count == 1 && s.linkItems(at(first, "Next")).first?.link.actions.first.map { abs($0.time - 0.4) < 0.001 } == true); try pointerChecks(k, a, at); print("actiontest: \(k.ok) ok, \(k.bad) bad"); k.g.stop(); return k.bad == 0 }
