import Foundation
import FigCodec

/// figtool folder overridetest : everything a copy may change on a layer, one thing at a time. Each has to show at once, survive a change of the component,
/// come through a swap to another variant, be listed, be taken back alone while the rest stays, and be the same after saving and opening.
func overrideTest(_ dir: URL) throws -> Bool {
  try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true); let u = dir.appendingPathComponent("over.fig"), v = dir.appendingPathComponent("over-out.fig")
  defer { try? FileManager.default.removeItem(at: u); try? FileManager.default.removeItem(at: v) }
  var ok = 0, bad = 0; func check(_ w: String, _ b: Bool, _ more: @autoclosure () -> String = "") { if b { ok += 1 } else { bad += 1; print("FAIL", w, more()) } }
  func paint(_ l: [Paint]?) -> String { (l ?? []).map { "\($0.type) \($0.color.map { ($0 * 1000).rounded() }) \($0.opacity) \($0.visible) \($0.stops.count)" }.joined(separator: ";") }
  func look(_ n: Node) -> [String: String] { let p = n.p; return ["fill": paint(p.fills), "stroke": paint(p.strokes), "width": "\(p.strokeWeight ?? 1) \(p.sides ?? [])", "side": "\(p.strokeAlign ?? 9)", "dash": "\(p.dash ?? [])", "corners": "\(p.radii ?? [])", "opacity": "\(((p.opacity ?? 1) * 100).rounded())", "shown": "\(p.visible != false)",
    "effects": (p.effects ?? []).map { "\($0.type) \($0.radius) \($0.offset)" }.joined(separator: ";"), "words": p.text ?? "", "font": "\(p.font ?? []) \(p.fontSize ?? 0)"] }
  typealias Try = (name: String, text: Bool, keys: Set<String>, says: String, make: (Scene, Node) throws -> Step)
  func c(_ e: Edit...) -> (Scene, Node) throws -> Step { { s, n in try s.change([(n, e)]) } }
  func t(_ f: @escaping (Scene, inout TextModel) throws -> Void) -> (Scene, Node) throws -> Step { { s, n in try s.changeText(n) { s in var m = try s.textModel(n); try f(s, &m); try s.write(n, m) } } }
  let list: [Try] = [("fill colour", false, ["fill"], "Fill", c(.fill([1, 0, 0]))), ("fill opacity", false, ["fill"], "Fill", c(.paint(.fills, .opacity(0, 0.3)))), ("another fill", false, ["fill"], "Fill", c(.paint(.fills, .add))), ("no fill", false, ["fill"], "Fill", c(.paint(.fills, .remove(0)))), ("gradient", false, ["fill"], "Fill", c(.paint(.fills, .kind(0, 1)))),
    ("stroke", false, ["stroke"], "Stroke", c(.paint(.strokes, .add))), ("stroke width", false, ["width"], "Stroke", c(.strokeWeight(5))), ("stroke place", false, ["side"], "Stroke", c(.look(.side(2)))), ("dashes", false, ["dash"], "Stroke", c(.look(.dash([4, 2])))),
    ("corners", false, ["corners"], "Corners", c(.radius(9))), ("one corner", false, ["corners"], "Corners", c(.look(.corners([12, nil, nil, nil])))), ("opacity", false, ["opacity"], "Opacity", c(.opacity(0.4))), ("hidden", false, ["shown"], "Visibility", c(.visible(false))), ("shadow", false, ["effects"], "Effects", c(.effect(.add(1)))), ("blur", false, ["effects"], "Effects", c(.effect(.add(2)))),
    ("words", true, ["words"], "Text", t { _, m in m.replace(0..<m.chars.count, with: "Other words", style: m.ids.first ?? 0) }), ("letter size", true, ["font"], "Text style", t { s, m in try s.restyle(&m, nil, .size(22)) }), ("text colour", true, ["fill"], "Fill", c(.fill([0, 0, 1]))), ("text opacity", true, ["opacity"], "Opacity", c(.opacity(0.5))), ("hidden text", true, ["shown"], "Visibility", c(.visible(false)))]
  // One design with a component of two variants that hold a box and a text of the same names. Every try gets a copy of its own.
  try Blank.write(to: u); let g = try Engine(u), s = g.scene, p = try s.page(0); s.shown = p; defer { g.stop() }
  func made(_ f: () throws -> Node) throws -> Node { var n: Node!; _ = try s.recorded { n = try f() }; return n }
  let frame = try made { try s.create("FRAME", name: "Row", in: p, frame: CGRect(x: 0, y: 0, width: 200, height: 100)) }, box = try made { try s.create("ROUNDED_RECTANGLE", name: "Box", in: frame, frame: CGRect(x: 10, y: 10, width: 60, height: 40)) }
  var m = TextModel(); m.base.size = 14; m.autoSize = 1; m.replace(0..<0, with: "Words", style: 0); let text = try made { try s.createText(m, in: frame, at: CGPoint(x: 90, y: 20)) }; _ = try s.change([(text, [.rename("Label")])])
  let main = try s.makeComponent([frame]).1, pair: Node = try s.addVariant(main).1
  let other: Node = pair.p.type == "SYMBOL" ? pair : pair.children.first { $0.p.type == "SYMBOL" && $0 !== main }!
  func same(_ a: Node, _ n: String) -> Node { a.children.first { $0.p.name == n }! }; // Something nothing below tries: what two variants don't agree on doesn't carry over (parttest looks at that).
  _ = try s.change([(same(other, "Box"), [.look(.blend(3))])])
  var ends: [(Int, [[String: String]])] = []
  for (k, x) in list.enumerated() {
    let a = try s.placeCopy(of: main.index, in: p, at: CGPoint(x: 400 + 250 * CGFloat(k % 5), y: 300 * CGFloat(k / 5))).1, part = x.text ? "Label" : "Box", n = same(a, part), was = look(n)
    // The try itself, on top of something else that must stay.
    let extra: Edit = x.keys.contains("opacity") ? (x.text ? .fill([0.2, 0.2, 0.2]) : .radius(3)) : .opacity(0.7); _ = try s.change([(n, [extra])]); let beside = look(n); let st = try x.make(s, n), now = look(n)
    let moved = Set(now.keys.filter { now[$0] != beside[$0] }); check("\(x.name): shows", x.keys.isSubset(of: moved), "\(moved)"); check("\(x.name): changes nothing else", moved.subtracting(x.keys).isEmpty, "\(moved.subtracting(x.keys))")
    check("\(x.name): as written", look(same(try s.layer(a.index), part)) == now); check("\(x.name): the component stays", look(same(main, part)) == (was)); let und = s.revert(st, g.archive); check("\(x.name): undone", look(same(a, part)) == beside); _ = s.revert(und, g.archive); check("\(x.name): done again", look(same(a, part)) == now)
    // The component changes in another way: the copy keeps its own and takes the rest.
    let push: Edit = x.keys.contains("effects") ? .opacity(0.95) : .effect(.add(0)), mb = same(main, part), ps = try s.change([(mb, [push])]); check("\(x.name): stays when the component changes", x.keys.allSatisfy { look(same(a, part))[$0] == now[$0] }); if !x.keys.contains("effects") { check("\(x.name): takes the component's new effect", look(same(a, part))["effects"] != now["effects"]) }; _ = s.revert(ps, g.archive)
    // To the other variant and back.
    let sw = try s.swap(a, to: other.index); check("\(x.name): stays after a swap", x.keys.allSatisfy { look(same(a, part))[$0] == now[$0] }, "\(x.keys.map { look(same(a, part))[$0] ?? "" }) not \(x.keys.map { now[$0] ?? "" })"); check("\(x.name): written so", look(same(try s.layer(a.index), part)) == look(same(a, part)))
    let bk = try s.swap(a, to: main.index); check("\(x.name): the same after swapping back", look(same(a, part)) == now, "\(look(same(a, part)).filter { now[$0.key] != $0.value })"); _ = (sw, bk)
    // Listed, and taken back alone.
    let n2 = same(a, part), diff = s.differences(n2), mine = diff.filter { $0.what == x.says }; check("\(x.name): listed as \(x.says)", mine.count == 1, "\(diff.map { $0.what })"); guard mine.count == 1 else { continue }
    let re = try s.reset(n2, mine), after = look(same(a, part)); check("\(x.name): taken back alone", x.keys.allSatisfy { after[$0] == was[$0] }, "\(x.keys.map { after[$0] ?? "" }) not \(x.keys.map { was[$0] ?? "" })"); check("\(x.name): the other change stays", after.filter { !x.keys.contains($0.key) } == beside.filter { !x.keys.contains($0.key) }); _ = s.revert(re, g.archive); check("\(x.name): there again", look(same(a, part)) == now)
    ends.append((a.index, a.children.map(look))) }
  try s.export(from: g.archive, to: v); let e = try Engine(v); defer { e.stop() }
  for (i, l) in ends { guard let q = try e.scene.lookUp(s.id(try s.layer(i)))?.node else { check("still there", false); continue }; check("the same after opening", q.children.map(look) == l) }
  print(bad == 0 ? "PASS" : "FAIL", "checks passed:", ok, "failed:", bad); return bad == 0
}
