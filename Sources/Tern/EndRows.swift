import AppKit
import FigCodec

/// How the ends of open lines look: a pair for a line with two ends, one list for several, and the points chosen while a vector is edited.
extension Editor {
  /// One list of ends. `now` nil when they differ. Each is shown on the canvas while the pointer rests on it.
  func endMenu(_ help: String, _ now: Int?, _ l: [Node], _ edit: @escaping (Int) -> Edit, pick: @escaping (Edit) -> Void) -> Dropdown {
    let d = Dropdown(help: help), all = LineCap.allCases, k = now.map { v in all.firstIndex { $0.rawValue == v } }; d.items = all.map(\.title) + (k == .some(nil) ? ["Other"] : [])
    if let k { d.index = k ?? all.count } else { d.isMixed = true }
    d.pick = { if all.indices.contains($0) { pick(edit(all[$0].rawValue)) } }; tries(d, l) { all.indices.contains($0) ? [edit(all[$0].rawValue)] : [] }; return d }
  /// Start point and End point beside each other, with the button that swaps them.
  func endPair(_ n: Node, _ a: Int, _ b: Int, _ l: [Node], _ edit: @escaping (Int?, Int?) -> Edit) -> NSView {
    let send = { [weak self] (e: Edit) in self?.apply(n, e); return }, swap = Button("", icon: "arrow.left.arrow.right", .ghost, help: "Swap the ends") { send(edit(b, a)) }
    return Captioned("Start point", "End point", row: Group.row(Group.pair(endMenu("Start of the line", a, l, { edit($0, nil) }, pick: send), endMenu("End of the line", b, l, { edit(nil, $0) }, pick: send)), swap)) }

  /// A vector with one open line has the pair, under its position and weight.
  func vectorEnds(_ n: Node) -> [NSView] {
    guard n.p.type == "VECTOR", n.isLoose, let g = engine else { return [] }; let l = g.sync { g.scene.openEnds(n) }; guard l.count == 2 else { return [] }
    return [endPair(n, l[0].cap, l[1].cap, [n]) { a, b in .shape(.ends([l[0].point: a ?? l[0].cap, l[1].point: b ?? l[1].cap])) }] }
  /// In the stroke window: the ends chosen while points are edited, or all of them when there is no pair: one end, or more than two.
  func endSetting(_ n: Node) -> [NSView] {
    // In an instance the ends change together, and only where the component gives them none of their own.
    if n.insideInstance { guard let g = engine, g.sync({ g.scene.endsTogether(n) }) else { return [] }; return [Setting("End points", endMenu("End points", Int(n.p.strokeCap ?? 0), [n], { .shape(.cap($0)) }, pick: { [weak self] in self?.apply(n, $0) }), wide: 128)] }
    guard n.p.type == "VECTOR", n.isLoose, let g = engine else { return [] }; let l = g.sync { g.scene.openEnds(n) }, held = points?.parts.first { $0.node === n }?.chosen ?? []; let mine = held.isEmpty ? l : l.filter { held.contains($0.point) }
    guard !mine.isEmpty, held.isEmpty ? l.count != 2 : mine.count == held.count else { return [] }; let caps = Set(mine.map(\.cap)), title = mine.count == 1 ? "End point" : "End points"
    return [Setting(title, endMenu(title, caps.count == 1 ? caps.first : nil, [n], { v in .shape(.ends(Dictionary(uniqueKeysWithValues: mine.map { ($0.point, v) }))) }, pick: { [weak self] in self?.apply(n, $0) }), wide: 128)] }
}
