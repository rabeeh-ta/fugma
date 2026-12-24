import Foundation
import FigCodec

/// figtool file varuse : which variable sets the drawn layers really follow, page by page, and how many colours follow nothing.
func variableUse(_ doc: FigDocument, _ scene: Scene) throws {
  struct Tally { var solid = 0, linked = 0, lost = 0 }
  var perSet: [GUID: Int] = [:], used = Set<GUID>(), differs = 0
  let list = scene.modes.groups(items: true), sets = Dictionary(list.map { ($0.id, $0) }) { a, _ in a }, home = Dictionary(list.flatMap { g in g.items.map { ($0.id, g.id) } }) { a, _ in a }; var strays: [GUID: Int] = [:], why: [String: Int] = [:]
  for k in scene.pages.indices {
    let root = try scene.page(k); var t = Tally()
    func go(_ n: Node) {
      for (l, _) in [(n.p.fills, 0), (n.p.strokes, 1)] { for p in l ?? [] where p.type == 0 && p.visible { t.solid += 1
        if let g = p.colorVar { t.linked += 1; used.insert(g); if let v = scene.variable(g) { if let s = home[g] { perSet[s, default: 0] += 1 } else { strays[g, default: 0] += 1 }; if p.color.count > 2, Swift.zip(v.prefix(3), p.color.prefix(3)).contains(where: { abs($0 - $1) > 0.004 }) { differs += 1 } } else { t.lost += 1; let i = scene.position(g), k = i.map { "\(scene.kind($0)) plain \(String(describing: scene.modes.plain(g)))" } ?? "not here"; why[k, default: 0] += 1 } } } }
      n.children.forEach(go) }
    go(root); if t.solid > 0 { print("page \(k): \(t.solid) plain colours, \(t.linked) follow a variable (\(t.linked * 100 / t.solid)%), \(t.lost) lost") } }
  for (g, n) in perSet.sorted(by: { $0.value > $1.value }) { let s = sets[g]; print("\(n) uses: set \(g >> 32):\(g & 0xffffffff) \(s?.name ?? "NOT LISTED") library \(s?.library ?? false) variables used \(used.filter { home[$0] == g }.count) of \(s?.items.count ?? 0)") }
  for s in sets.values where perSet[s.id] == nil { print("0 uses: \(s.id >> 32):\(s.id & 0xffffffff) \(s.name) library \(s.library)") }
  print("follow a variable the list does not show:", strays.values.reduce(0, +), "with", strays.count, "variables")
  for (k, n) in why.sorted(by: { $0.value > $1.value }).prefix(8) { print("lost \(n):", k) }
  print("drawn in another colour than the first mode says:", differs)
}
