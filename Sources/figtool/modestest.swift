import CoreGraphics
import Foundation
import FigCodec

/// figtool file modestest pages out.fig : looks at pages in other modes, sets modes, changes a value, undoes it all, saves and opens again.
/// `pages` is a number, a list such as 3,8 or all. What a colour should be is worked out here a second time, straight from the records.
func modesTest(_ doc: FigDocument, _ scene: Scene, _ file: URL, pages: String, out: URL) throws -> Bool {
  var good = 0, bad = 0; func check(_ w: String, _ b: Bool, _ more: @autoclosure () -> String = "") { if b { good += 1 } else { bad += 1; print("FAIL", w, more()) } }
  func ms(_ t: Date) -> String { String(format: "%.1f ms", Date().timeIntervalSince(t) * 1000) }
  let zip = try Archive(file), m = scene.modes; check("off when opened", !m.on)
  var t = Date(); let sets = m.groups(items: false); print("sets with modes:", sets.count, "found in", ms(t)); t = Date(); let all = m.groups(items: true); print("all sets:", all.count, "with", all.reduce(0) { $0 + $1.items.count }, "variables in", ms(t))
  guard !sets.isEmpty else { print("nothing to switch"); return true }

  // The same again from plain dictionaries.
  func id(_ v: Any?) -> GUID? { guard let g = v as? Dict else { return nil }; return GUID(UInt64(g["sessionID"] as? Int ?? 0) << 32 | UInt64(g["localID"] as? Int ?? 0)) }
  func record(_ i: Int, _ want: Set<String>) throws -> Dict { var o: Dict = [:]; try doc.visit(i) { f, r in guard want.contains(f.name) else { return }; if f.isArray { o[f.name] = try (0..<(try r.varuint())).map { _ in try plain(doc.schema, f.type, &r) } } else { o[f.name] = try plain(doc.schema, f.type, &r) } }; return o }
  var keys: [String: GUID] = [:], values: [GUID: (set: Any?, list: [(GUID, Dict)])] = [:], first: [GUID: GUID] = [:]
  for i in doc.nodes.indices { let k = scene.kind(i); guard k == "VARIABLE" || k == "VARIABLE_SET" else { continue }
    let f = try record(i, ["key", "variableSetID", "variableDataValues", "variableSetModes"]), g = scene.guid(of: i); if let s = f["key"] as? String { keys[s] = g }
    if k == "VARIABLE_SET" { first[g] = f.list("variableSetModes").min { ($0["sortPosition"] as? String ?? "").utf8.lexicographicallyPrecedes(($1["sortPosition"] as? String ?? "").utf8) }.flatMap { id($0["id"]) } }
    else { values[g] = (f["variableSetID"], ((f["variableDataValues"] as? Dict)?.list("entries") ?? []).compactMap { e in id(e["modeID"]).map { ($0, (e["variableData"] as? Dict)?["value"] as? Dict ?? [:]) } }) } }
  func ref(_ v: Any?) -> GUID? { guard let d = v as? Dict else { return nil }; return id(d["guid"]) ?? ((d["assetRef"] as? Dict)?["key"] as? String).flatMap { keys[$0] } }
  func want(_ g: GUID, _ picks: [GUID: GUID], _ deep: Int = 0) -> [CGFloat]? {
    guard deep < 16, let v = values[g] else { return nil }; let s = ref(v.set), mode = s.flatMap { picks[$0] ?? first[$0] }, x = (v.list.first { $0.0 == mode } ?? v.list.first)?.1
    if let c = x?["colorValue"] as? Dict { return ["r", "g", "b", "a"].map { k in CGFloat((c[k] as? Double) ?? Double(c[k] as? Float ?? 0)) } }; if let e = x?["expressionValue"] as? Dict { let l = e.list("expressionArguments").compactMap { $0["value"] as? Dict }; guard l.count == 2, var c = ref(l[0]["alias"]).flatMap({ want($0, picks, deep + 1) }), let p = (l[1]["floatValue"] as? CGFloat).map(Double.init) ?? (l[1]["floatValue"] as? Float).map(Double.init) ?? l[1]["floatValue"] as? Double else { return nil }; c[3] *= CGFloat(p / 100); return c }
    return ref(x?["alias"]).flatMap { want($0, picks, deep + 1) } }
  var tested = 0, off = 0; for g in values.keys { if let a = scene.variable(g) { tested += 1; if let b = want(g, [:]), zip2(a, b) { continue }; off += 1 } }
  check("colours without a choice", off == 0 && tested > 0, "\(off) of \(tested)"); print(tested, "colours agree with a second reading")

  func state(_ n: Node) -> String { let p = n.p; func l(_ q: [Paint]?) -> String { q.map { $0.map { "\($0.type) \($0.color) \($0.opacity) \($0.visible) \($0.stops.map { "\($0.0) \($0.1)" })" }.joined(separator: "|") } ?? "-" }
    return "\(n.index) \(l(p.fills)) \(l(p.strokes)) \(p.size ?? .zero) \(p.transform ?? .identity) \(p.visible ?? true) \(p.opacity ?? 1) \(p.text ?? "") \((p.effects ?? []).map { "\($0.type) \($0.color) \($0.radius)" }) \(p.styleTable?.count ?? 0) \(p.glyphs?.count ?? -1)" }
  func whole(_ p: Node) -> [String] { var o: [String] = [], todo = [p]; while let n = todo.popLast() { o.append(state(n)); todo += n.children }; return o }
  func load(_ p: Node, _ most: Int) -> Int { var c = 0, todo = [p]; while let n = todo.popLast(), c < most { c += 1; todo += n.children }; return c }
  let painter = Painter(scene, zip); func shot(_ p: Node) -> Data? { guard let f = p.children.first(where: { $0.p.visible != false && ($0.p.size?.width ?? 0) > 50 }) else { return nil }; let r = f.pageFrame; return painter.render(p, CGRect(x: r.minX, y: r.minY, width: min(r.width, 1600), height: min(r.height, 1600)), scale: 0.5)?.dataProvider?.data as Data? }
  let other = Dictionary(sets.map { ($0.id, $0.modes[1].id) }, uniquingKeysWith: { a, _ in a }), list = pages == "all" ? Array(scene.pages.indices) : pages.split(separator: ",").compactMap { Int($0) }
  var differing = 0, colours = 0, wrong = 0, chosenPage = -1, chosenFrame = -1
  for n in list { try autoreleasepool {
    m.show([:]); scene.trim(); let page = try scene.page(n); scene.shown = page; let c = load(page, 60_000); guard c < 60_000 else { print("page", n, "is too large for this"); return }
    let plain = whole(page), before = shot(page)
    var t = Date(); m.show(other); Relook.all(scene, page); let took = ms(t); let now = whole(page), after = shot(page)
    // Every colour with a variable, in copies too.
    var todo = [page]; while let k = todo.popLast() { todo += k.children; for p in (k.p.fills ?? []) + (k.p.strokes ?? []) + (k.p.styleTable ?? [:]).values.flatMap({ $0 }) { guard let g = p.colorVar, let w = want(g, other) else { continue }; colours += 1; if !Swift.zip(w, p.color).prefix(3).allSatisfy({ abs($0 - $1) < 0.001 }) { wrong += 1; if wrong < 4 { print("  wrong at #\(k.index)", w, p.color) } } } }
    let changed = Swift.zip(plain, now).filter { $0 != $1 }.count; if changed > 0 { differing += 1; if chosenPage < 0 { for f in page.children.flatMap({ $0.p.type == "SECTION" ? $0.children : [$0] }) where f.p.type == "FRAME" && f.hasChildren && firstVariable(f, values.keys.filter { ref(values[$0]!.set) == sets[0].id }) != nil { chosenPage = n; chosenFrame = f.index; break } } }
    t = Date(); let again = try scene.page(n), read = whole(again); check("page \(n) read again in that mode", read == now)
    m.show([:]); Relook.all(scene, page); let back = whole(page); check("page \(n) back to the design", back == plain, "\(Swift.zip(back, plain).filter { $0 != $1 }.count) differ"); check("page \(n) picture", shot(page) == before); check("off", !m.on)
    print("page", n, c, "layers,", changed, "look different, switched in", took, after == before ? "" : "| the picture differs") } }
  check("colours in the other mode", wrong == 0 && (colours > 0 || differing == 0), "\(wrong) of \(colours)"); print(colours, "colours in the other mode agree;", differing, "of", list.count, "pages look different")
  check("the design is as it was", !doc.hasChanges)

  // A mode of its own for one frame, a changed colour, saving.
  if chosenPage < 0 { print(good, "passed,", bad, "failed"); return bad == 0 }
  scene.trim(); let page = try scene.page(chosenPage); scene.shown = page; _ = load(page, 60_000); let start = whole(page), f = page.children.flatMap { $0.p.type == "SECTION" ? $0.children : [$0] }.first { $0.index == chosenFrame }!, set = sets.max { a, b in uses(f, a.id, values.mapValues { ref($0.set) }) < uses(f, b.id, values.mapValues { ref($0.set) }) }!
  t = Date(); let s1 = try m.choose(set.modes[1].id, for: set.id, on: [f]); Relook.all(scene, page, nodes: [f]); print("mode of a frame set in", ms(t)); let dark = whole(page); check("the frame differs", dark != start); check("one layer changed", s1.count == 1 && doc.editedCount == 1)
  for g in page.children where g !== f && g !== f.parent { let a = whole(g); if !a.allSatisfy({ start.contains($0) }) { check("other frames stay", false, "#\(g.index)") }; if good > 400 { break } }
  let link = f.p.type == "FRAME" ? firstVariable(f, values.keys.filter { ref(values[$0]!.set) == set.id }) : nil
  var steps = [s1]; if let g = link { t = Date(); steps.append(try m.assign(.color([0.25, 0.5, 0.75, 1]), to: g, mode: set.modes[1].id)); Relook.all(scene, page); print("a colour changed in", ms(t)); var hit = false, todo = [f]; while let k = todo.popLast() { todo += k.children; hit = hit || (k.p.fills ?? []).contains { $0.colorVar == g && $0.color[0] == 0.25 && $0.color[2] == 0.75 } }; check("the new colour shows", hit) }
  let shown = whole(page); try scene.export(from: zip, to: out, changes: doc.changes)
  let e = try Engine(out); check("on when opened again", e.scene.modes.on); check("records but the changed ones are the same", (0..<doc.nodes.count).allSatisfy { doc.isEdited($0) || e.scene.doc.message[e.scene.doc.nodes[$0]] == doc.message[doc.nodes[$0]] })
  let q = try e.scene.page(chosenPage); check("opened again it looks the same", whole(q).map { $0 } == shown, "\(Swift.zip(whole(q), shown).filter { $0 != $1 }.count) differ"); e.stop()
  for s in steps.reversed() { _ = scene.revert(s, zip) }; Relook.all(scene, page); check("undone", whole(page) == start && !doc.hasChanges, "\(Swift.zip(whole(page), start).filter { $0 != $1 }.count) differ")
  print(good, "passed,", bad, "failed"); return bad == 0
}
private func zip2(_ a: [CGFloat], _ b: [CGFloat]) -> Bool { a.count == b.count && Swift.zip(a, b).allSatisfy { abs($0 - $1) < 0.001 } }
private func uses(_ f: Node, _ set: GUID, _ sets: [GUID: GUID?]) -> Int { var c = 0, todo = [f]; while let k = todo.popLast() { todo += k.children; for p in k.p.fills ?? [] { if let g = p.colorVar, sets[g] ?? nil == set { c += 1 } } }; return c }
private func firstVariable(_ f: Node, _ l: [GUID]) -> GUID? { let s = Set(l); var todo = [f]; while let k = todo.popLast() { if k.p.visible != false, let g = (k.p.fills ?? []).compactMap(\.colorVar).first(where: s.contains) { return g }; todo += k.children }; return nil }
