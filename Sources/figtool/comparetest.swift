import Foundation
import CoreGraphics
import FigCodec

private func design(_ u: URL) throws -> (Archive, Scene) { let z = try Archive(u); guard let c = try z.view("canvas.fig") else { throw FigError.badHeader }; return (z, try Scene(FigDocument(canvas: c))) }
private func megabytes() -> Int { var i = task_vm_info_data_t(), n = mach_msg_type_number_t(MemoryLayout<task_vm_info_data_t>.size / 4); _ = withUnsafeMutablePointer(to: &i) { $0.withMemoryRebound(to: integer_t.self, capacity: Int(n)) { task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), $0, &n) } }; return Int(i.phys_footprint >> 20) }
private func all(_ v: Versions, first: Int? = nil) -> [Differing] { var l: [Differing] = []; _ = v.find(first: first) { d, _ in l += d }; return l }

/// figtool file compare other : what differs, in numbers
func compareFiles(_ a: URL, _ b: URL) throws {
  var t = Date(); let (_, n) = try design(a), (_, o) = try design(b); print("read both:", ms(t), "memory", megabytes(), "MB"); t = Date()
  let v = Versions(new: n, old: o), l = all(v); print("compared:", ms(t), "memory", megabytes(), "MB, in both", v.shared, v.related ? "" : "(not versions of one design)")
  for p in Set(l.map { [$0.page, $0.oldPage] }).sorted(by: { $0.lexicographicallyPrecedes($1) }) { let q = l.filter { [$0.page, $0.oldPage] == p }; print("page \(p[0]) (was \(p[1])): added \(q.filter { $0.kind == .added }.count), removed \(q.filter { $0.kind == .removed }.count), changed \(q.filter { $0.kind == .changed }.count)") }
  print(Dictionary(grouping: l.filter { $0.kind == .changed }, by: \.what.words).mapValues(\.count).sorted { $0.value > $1.value }.prefix(20).map { "\($0.key) \($0.value)" }.joined(separator: " | "))
}

/// figtool file comparetest folder : a second version is made by editing in memory and exporting, and exactly those edits have to be found
func compareTest(_ u: URL, _ dir: URL, keep: Bool = false) throws {
  var ok = 0, bad = 0; func check(_ w: String, _ b: Bool) { if b { ok += 1 } else { bad += 1; print("FAIL", w) } }
  let fm = FileManager.default; try fm.createDirectory(at: dir, withIntermediateDirectories: true); let out = dir.appendingPathComponent("changed.fig"); defer { if !keep { try? fm.removeItem(at: out) } }
  var t = Date(); let (zip, s) = try design(u); print("read:", ms(t), "memory", megabytes(), "MB")
  // The same file twice. The second reading is a copy of its own, as in the app.
  t = Date(); let (_, was) = try design(u); print("read again:", ms(t), "memory", megabytes(), "MB")
  var times: [Double] = []; for k in 0..<7 { t = Date(); let v = Versions(new: s, old: was), l = all(v, first: k % 2 == 0 ? 0 : nil); times.append(Date().timeIntervalSince(t) * 1000); check("a file compared with itself, round \(k): \(l.count)", l.isEmpty && v.shared > 0 && v.related) }
  print(String(format: "same file: first %.0f ms, then middle %.0f, worst %.0f, memory %d MB", times[0], times.dropFirst().sorted()[3], times.dropFirst().max()!, megabytes()))

  // Layers whose neighbours stay put when they change: not in anything that arranges, fits or combines its contents, nor in a component.
  var want: [GUID: Differing.What] = [:], added = Set<GUID>(), gone: [GUID: Int] = [:], used = Set<Int>(), steps = 0
  func free(_ n: Node) -> Bool { !n.insideInstance && n.p.visible != false && !used.contains(n.index) && n.p.transform.map { $0.a == 1 && $0.b == 0 } ?? false }
  func pick(_ what: String, on pages: [Node], _ f: (Node) -> Bool) -> Node? {
    for p in pages { var todo: [(Node, Bool)] = p.children.map { ($0, true) }.reversed(), seen = 0
      while let (n, fits) = todo.popLast(), seen < 6000 { seen += 1
        if fits, free(n), f(n) { used.insert(n.index); return n }
        if !n.insideInstance, ["FRAME", "SECTION"].contains(n.p.type), !used.contains(n.index), n.children.count < 400 { let set = n.children.contains { $0.p.type == "SYMBOL" }; todo += n.children.map { ($0, fits && !n.arranges && !n.isGroup && !set) } } } }
    print("nothing here for:", what); return nil }
  var pages: [Node] = []; for k in s.pages.indices where pages.count < 6 { let p = try s.page(k); if p.children.count > 1 { pages.append(p) } }
  func edit(_ n: Node, _ w: Differing.What, _ e: [Edit]) throws { _ = try s.change([(n, e)]); want[s.guid(of: n.index), default: []].formUnion(w); steps += 1 }
  let box = { (n: Node) in ["FRAME", "ROUNDED_RECTANGLE"].contains(n.p.type) && n.p.fills?.first?.type == 0 && !n.isGroup }
  let plain = { (n: Node) in n.p.type == "ROUNDED_RECTANGLE" || n.p.type == "FRAME" && !n.isGroup && !n.arranges && !n.hasChildren }, card = { (n: Node) in plain(n) || n.p.type == "FRAME" && !n.isGroup }
  let last = pages.count > 1 ? [pages[1]] + pages : pages
  if let n = pick("move", on: pages, { _ in true }) { try edit(n, .moved, [.move(CGPoint(x: n.p.transform!.tx + 13, y: n.p.transform!.ty))]) }
  if let n = pick("fill", on: last, box) { try edit(n, .fill, [.paint(.fills, .color(0, [0.11, 0.52, 0.93]))]) }
  if let n = pick("opacity", on: pages, box) { try edit(n, .opacity, [.opacity(0.37)]) }
  if let n = pick("name", on: last, box) { try edit(n, .name, [.rename("Another name altogether")]) }
  if let n = pick("hide", on: pages, box) { try edit(n, .shown, [.visible(false)]) }
  // A border can take up space in a frame that arranges its contents, which then really changes size and moves its neighbours.
  if let n = pick("border in a layout", on: pages, { card($0) && $0.arranges }) { let size = n.p.size, near = ((n.parent?.children ?? []) + n.children).map { ($0, $0.p.transform) }
    try edit(n, .stroke, [.paint(.strokes, .add), .strokeWeight(3.25)]); print("border in a layout: size changed", n.p.size != size, "layers around and in it that moved", near.filter { $0.0.p.transform != $0.1 }.count)
    if n.p.size != size { want[s.guid(of: n.index)]!.insert(.size) }
    for (k, was) in near where k !== n && k.p.transform != was { want[s.guid(of: k.index), default: []].insert(.moved); used.insert(k.index) } }
  if let n = pick("stroke", on: pages, { card($0) && !$0.arranges }) { try edit(n, .stroke, [.paint(.strokes, .add), .strokeWeight(3.25)]) }
  if let n = pick("shadow", on: pages, card) { try edit(n, .effects, [.effect(.add(1))]) }
  if let n = pick("corners", on: pages, card) { try edit(n, .corners, [.radius(7.5)]) }
  if let n = pick("size and place", on: pages, plain) { try edit(n, [.size, .moved], [.move(CGPoint(x: 5.5, y: 6.5)), .resize(CGSize(width: n.p.size!.width + 21, height: n.p.size!.height + 4))]) }
  if let n = pick("copy moved", on: pages, { $0.p.type == "INSTANCE" }) { try edit(n, .moved, [.move(CGPoint(x: n.p.transform!.tx, y: n.p.transform!.ty - 17))]) }
  if let n = pick("fill in a copy", on: last, { n in n.p.type == "INSTANCE" && n.children.contains { $0.p.fills?.first?.type == 0 && $0.p.type != "INSTANCE" } }), let k = n.children.first(where: { $0.p.fills?.first?.type == 0 && $0.p.type != "INSTANCE" }) {
    _ = try s.change([(k, [.paint(.fills, .color(0, [0.9, 0.1, 0.35]))])]); want[s.guid(of: n.index)] = .fill; steps += 1 }
  if let n = pick("text", on: pages, { $0.p.type == "TEXT" && ($0.p.text?.count ?? 0) > 2 && (try? s.textModel($0).missingFonts.isEmpty) == true }) {
    let z = n.p.size, at = n.p.transform; _ = try s.changeText(n) { s in var m = try s.textModel(n); m.replace(0..<1, with: "Zq", style: m.ids[0]); try s.write(n, m) }; steps += 1
    var w: Differing.What = .text; if n.p.size != z { w.insert(.size) }; if n.p.transform != at { w.insert(.moved) }; want[s.guid(of: n.index)] = w }
  // A main component: its copies elsewhere look different, but only the component itself was changed.
  main: for p in pages { var todo = p.children, seen = 0; while let n = todo.popLast(), seen < 4000 { seen += 1; if n.insideInstance { continue }
    if n.p.type == "SYMBOL", !n.arranges, let k = n.children.first(where: { $0.p.fills?.first?.type == 0 && $0.p.type != "INSTANCE" && !$0.arranges }) { used.insert(n.index); try edit(k, .fill, [.paint(.fills, .color(0, [0.2, 0.8, 0.4]))]); break main }; if n.p.type != "INSTANCE" { todo += n.children } } }
  // What the design has no free layer for is not tried, so say how much was.
  let host = pages[0]
  let made = try s.create("FRAME", name: "Quite new", in: host, frame: CGRect(x: -900, y: -900, width: 300, height: 200)); added.insert(s.guid(of: made.index)); used.insert(made.index)
  let inner = try s.create("ELLIPSE", name: "Inside it", in: made, frame: CGRect(x: 10, y: 10, width: 50, height: 50)); steps += 2; _ = inner
  if let n = pick("into another frame", on: [host], { _ in true }) { _ = try s.move([n], into: made, at: 0); want[s.guid(of: n.index)] = [.parent, .moved]; steps += 1 }
  if let n = pick("remove", on: last, { $0.hasChildren && $0.p.type == "FRAME" && !$0.children.contains { $0.p.type == "SYMBOL" || $0.hasChildren } }) { let g = s.guid(of: n.index); gone[g] = s.everything(in: n.index).count - 1; _ = try s.delete([n]); steps += 1 }
  let kept = s.guid(of: made.index); print("edits:", steps, "on", pages.count, "pages")

  func report(_ name: String, _ v: Versions, swapped: Bool = false, _ g: (Differing) -> GUID, first: Int?) {
    var calls = 0, l: [Differing] = []; let t = Date(); var early = 0.0
    _ = v.find(first: first) { d, done in calls += 1; if calls == 1 { early = Date().timeIntervalSince(t) * 1000 }; l += d }
    print(String(format: "%@: %d differences, first after %.0f ms, all after %.0f ms, memory %d MB", name, l.count, early, Date().timeIntervalSince(t) * 1000, megabytes()))
    let ch = Dictionary(l.filter { $0.kind == .changed }.map { (g($0), $0.what) }, uniquingKeysWith: { a, _ in a }), plus = l.filter { $0.kind == (swapped ? .removed : .added) }, minus = l.filter { $0.kind == (swapped ? .added : .removed) }
    for (k, w) in want where ch[k] != w { check("\(name): \(Scene.name(k)) should be \(w.words), is \(ch[k]?.words ?? "missing")", false) }
    for (k, w) in ch where want[k] == nil { check("\(name): \(Scene.name(k)) was not edited, but is said to be \(w.words)", false) }
    check("\(name): changed", ch.count == want.count); check("\(name): added", Set(plus.map(g)) == added && plus.first?.inside == 1); check("\(name): removed", Set(minus.map(g)) == Set(gone.keys) && minus.allSatisfy { gone[g($0)] == $0.inside })
    check("\(name): each once", Set(l.map(g)).count == l.count)
    check("\(name): a place for each", l.filter { $0.page >= 0 }.allSatisfy { d in v.frame(d, old: d.kind == .removed) != nil }); if let d = plus.first { check("\(name): right place", v.frame(d, old: swapped)?.rect == CGRect(x: -900, y: -900, width: 300, height: 200)) }
  }
  report("edits in memory", Versions(new: s, old: was), { $0.kind == .removed ? was.guid(of: $0.old) : s.guid(of: $0.new) }, first: 0)
  // Places worked out from the records are those of the layers themselves.
  do { let v = Versions(new: s, old: was); for d in all(v) where d.new >= 0 && d.page >= 0 { let page = try s.page(d.page); guard let way = s.climb(d.new)?.chain.dropLast().reversed() else { check("path", false); continue }
    var n: Node? = page; for i in way { n = n?.children.first { $0.index == i } }; if let n, let f = v.frame(d, old: false)?.rect { let q = n.pageFrame; check("place of \(d.new)", abs(q.minX - f.minX) + abs(q.minY - f.minY) + abs(q.width - f.width) + abs(q.height - f.height) < 0.05) } else { check("layer \(d.new)", false) } } }
  try s.export(from: zip, to: out); let (z2, s2) = try design(out)
  report("exported and read again", Versions(new: s2, old: was), { $0.kind == .removed ? was.guid(of: $0.old) : s2.guid(of: $0.new) }, first: 0)
  report("the other way round", Versions(new: was, old: s2), swapped: true, { $0.kind == .removed ? s2.guid(of: $0.old) : was.guid(of: $0.new) }, first: nil)
  // Everything counted as added: the longest list there can be.
  check("the new frame is there", s2.index(kept) != nil)
  // Saved by a newer program: every record of one version has other bytes, and still only the edits count.
  let c = try z2.view("canvas.fig")!; if c.count < 40 << 20 { let s3 = try Scene(FigDocument(canvas: Versions.newer(c)))
    report("newer format", Versions(new: s3, old: was), { $0.kind == .removed ? was.guid(of: $0.old) : s3.guid(of: $0.new) }, first: 0)
    report("newer format as the old one", Versions(new: was, old: s3), swapped: true, { $0.kind == .removed ? s3.guid(of: $0.old) : was.guid(of: $0.new) }, first: 0) }
  // Whole pages: one entry stands for all that is on it.
  if s.pages.count > 2 {
    let k = s.pages.count - 1, page = s.pages[k], g = s.guid(of: page), before = Set(all(Versions(new: s, old: was)).filter { $0.page != k && $0.oldPage != k }.map { $0.kind == .removed ? was.guid(of: $0.old) : s.guid(of: $0.new) })
    let title = s.title(s.pages[1]), on = was.everything(in: was.index(g)!).count - 1; _ = try s.renamePage(s.pages[1], title + " 2"); let named = s.guid(of: s.pages[1]); _ = try s.deletePage(page); let (_, fresh) = try s.addPage("Quite new page", at: 1)
    let v = Versions(new: s, old: was), l = all(v, first: 0), gone = l.filter { $0.kind == .removed && was.guid(of: $0.old) == g }, come = l.filter { $0.new == fresh }, other = l.first { $0.new >= 0 && s.guid(of: $0.new) == named }
    check("removed page: \(gone.first?.inside ?? -1) of \(on) inside", gone.count == 1 && gone[0].inside == on && gone[0].page == -1 && l.filter { $0.oldPage == k && $0.kind == .removed }.count == 1)
    check("added page", come.count == 1 && come[0].kind == .added && come[0].page == 1); check("renamed page", other?.what == .name)
    check("nothing else", Set(l.map { $0.kind == .removed ? was.guid(of: $0.old) : s.guid(of: $0.new) }) == before.union([g, named, s.guid(of: fresh)]))
    check("pages find each other", v.oldPage(for: 1) == nil && v.oldPage(for: 2) == 1 && v.oldPage(for: 0) == 0)
    if keep { try s.export(from: zip, to: dir.appendingPathComponent("pages.fig")) }
  }
  print(ok, "passed,", bad, "failed")
}
