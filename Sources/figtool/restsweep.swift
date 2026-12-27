import Foundation
import FigCodec

/// figtool file rest [seed]   pages, copied properties, and find and replace on a real design: copied, moved, deleted and taken back, with every byte compared. Says kinds and numbers, never words.
func restSweep(_ u: URL, seed: UInt64) throws -> Bool {
  setvbuf(stdout, nil, _IOLBF, 0); let g = try Engine(u), w = Sweep(g, seed, nil), s = g.scene; defer { g.stop() }; var bad = 0; func fail(_ t: String) { bad += 1; if bad < 25 { print("FAIL", t) } }
  let first = s.doc.edits; func left() -> Int { let now = s.doc.edits; return Set(first.keys).union(now.keys).filter { i in first[i] != now[i] && !((first[i] ?? Data()).isEmpty && (now[i] ?? Data()).isEmpty && i >= s.doc.nodes.count) }.count }
  func bare(_ n: Node) -> [String] { sweepTold(n).map { l in var l = l; if let a = l.firstIndex(of: "#"), let b = l[a...].firstIndex(of: " ") { l.removeSubrange(a..<b) }; if let r = l.range(of: " of ") { l.removeSubrange(r.lowerBound...) }; return l } }
  let order = s.pages; func at(_ record: Int) throws -> Node { guard let k = s.pages.firstIndex(of: record) else { throw Refusal(message: "no such page") }; return try s.page(k) }
  // A copy of a page looks the same, layer for layer. Main components on it are instances there.
  for i in order where (4..<4000).contains(s.everything(in: i).count) { try autoreleasepool {
    let q = try PageCopy(s, i); try q.make(); let (st, new) = try s.add(q), a = bare(try at(i)).dropFirst(), b = bare(try at(new)).dropFirst()
    func plain(_ l: String) -> String { l.replacingOccurrences(of: "SYMBOL ", with: "INSTANCE ").replacingOccurrences(of: #" size .* auto \d+$"#, with: "", options: .regularExpression) }
    let apart = Swift.zip(a, b).filter { plain($0) != plain($1) }; if a.count != b.count || !apart.isEmpty { fail("page of \(a.count) layers copied: \(b.count) layers, \(apart.count) different: " + sweepApart(Array(a), Array(b))) }
    _ = s.revert(st, g.archive); if left() > 0 || s.pages != order { fail("page copied and taken back: \(left()) records") }
    let gone = try s.deletePage(i); if s.pages.contains(i) { fail("page is still there") }; _ = s.revert(gone, g.archive); if left() > 0 || s.pages != order { fail("page deleted and taken back: \(left()) records") } } }
  if order.count > 1 { let st = try s.movePage(order[0], to: order.count - 1); if s.pages.last != order[0] { fail("a page moved to the end") }; _ = s.revert(st, g.archive); if left() > 0 || s.pages != order { fail("page moved and taken back") } }
  // Properties of one layer on another, of any kind.
  for i in order.indices where (4..<4000).contains(s.everything(in: order[i]).count) { s.trim(); let p = try s.page(i); s.shown = p; w.page = p; w.pageAt = i; w.start = s.doc.edits; var by: [String: [Node]] = [:]; w.every(p) { if $0 !== p, $0.p.size != nil { by[$0.p.type ?? "", default: []].append($0) } }
    for a in by.keys.sorted() { for b in by.keys.sorted() { guard let from = w.rng.pick(by[a]!), let to = w.rng.pick(by[b]!), let look = try? s.look(copied: from) else { continue }
      w.go("properties of \(a)", to) { let r = try s.wear(look, on: [to], g.archive); if let no = r.refused.first { _ = s.revert(r.step, g.archive); throw no }; return (r.step, nil) } } }
    let styles = s.sharedStyles(.text); for _ in 0..<12 { guard let n = w.rng.pick(by["TEXT"] ?? []), let st = w.rng.pick(styles) else { break }; w.go("a text style", n) { (try s.wear([n], .text, st), nil) }; w.go("no text style", n) { (try s.leave([n], .text), nil) } } }
  for (k, v) in w.bad.sorted(by: { $0.key < $1.key }) { fail("\(k): \(v.count)"); v.say.forEach { print("      " + $0) } }
  // Components changed on purpose, one change each: which copies nobody touched are written differently, and why.
  let mains = s.heads.indices.filter { s.kind($0) == "SYMBOL" && !s.isGone($0) }, tmp = FileManager.default.temporaryDirectory.appendingPathComponent("rest-\(getpid()).fig"); defer { try? FileManager.default.removeItem(at: tmp) }; var known: [String: Int] = [:], changed = 0
  if !mains.isEmpty { for (what, e) in [("larger", { .resize(CGSize(width: ($0.p.size?.width ?? 0) + 20, height: ($0.p.size?.height ?? 0) + 6)) }), ("corners", { _ in .radius(7) }), ("stroke", { _ in .strokeWeight(5) }), ("faded", { _ in .opacity(0.3) }), ("painted", { _ in .paint(.fills, .add) }), ("padding", { _ in .flow(.pads([9, 9, 9, 9])) })] as [(String, (Node) -> Edit)] { for deep in [false, true] { try autoreleasepool {
    s.trim(); let m = try s.layer(w.rng.pick(mains)!); var l: [Node] = []; w.every(m) { if $0 !== m, !$0.insideInstance, $0.p.size != nil { l.append($0) } }; guard let n = deep ? w.rng.pick(l) : m, let st = try? s.change([(n, [e(n)])]) else { return }; changed += 1
    try s.export(from: g.archive, to: tmp); let q = try Scene(FigDocument(canvas: Archive(tmp).view("canvas.fig")!)), r = try untouched(s, q); for (k, v) in r.known { known[k, default: 0] += v }
    if !r.other.isEmpty || r.gone > 0 { fail("component \(what)\(deep ? ", a \(n.p.type ?? "") in it" : ""): \(r.other.count) differences, \(r.gone) gone: " + r.other.prefix(5).joined(separator: " | ")) }
    _ = s.revert(st, g.archive); if left() > 0 { fail("component \(what), taken back: \(left()) records") } } } }
    print("components changed: \(changed)"); for (k, v) in known.sorted(by: { $0.key < $1.key }) { print("  \(v) x \(k)") } }
  // Words: every place is found again with the new ones, and one undo brings back every byte.
  s.trim(); s.shown = nil; let look = FileSearch(s); look.prepare(); let start = s.doc.edits
  /// How often the letter stands in each text of an instance as it is shown, and where its words are written.
  func told(_ i: Int) throws { let n = try s.layer(i); w.every(n) { if $0.p.type == "TEXT" { print("      text #\($0.index): \(($0.p.text ?? "").filter { $0 == "e" }.count) of \(($0.p.text ?? "").count), \(s.wordsWrittenForTests($0))") } } }
  for (old, new) in [("e", "ee"), ("a", ""), ("in", "x")] { func places(_ t: String) -> [Place] { look.refresh(); var l: [Place] = []; SwapFinder(s, look).find(.text(t, with: "", matchCase: true, wholeWord: false), only: nil, in: g, live: { true }) { l += $0 }; return l.filter { !$0.quiet } }
    let l = places(old), can = l.filter { $0.reason == nil }; let r = try s.swap(can, .text(old, with: new, matchCase: true, wholeWord: false)); let again = places(old), after = again.filter { $0.reason == nil }, hits = { (l: [Place]) in l.reduce(0) { $0 + $1.hits } }
    print("\"\(old)\": \(l.count) places, \(l.count - can.count) can't, \(r.result.refused.count) refused, \(hits(can)) times, \(hits(after)) after")
    let want = new.isEmpty || !new.contains(old) ? 0 : 2 * hits(can); if r.result.refused.isEmpty, hits(after) != want { fail("replaced: \(hits(after)) not \(want)"); let now = Dictionary(after.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a }), was = Set(can.map(\.id)); if want > 0 { for p in can where now[p.id]?.hits != 2 * p.hits { try told(p.host); print("      #\(p.host) \(s.kind(p.host)) in a copy \(p.inCopy): \(p.hits) before, \(now[p.id]?.hits ?? 0) after\(again.first { $0.id == p.id }.map { ", " + ($0.reason ?? "no reason") } ?? ", not found"), others there \(again.filter { $0.host == p.host }.map(\.hits)), before \(l.filter { $0.host == p.host }.map(\.hits))") }; for p in after where !was.contains(p.id) { print("      new: #\(p.host) \(s.kind(p.host)) in a copy \(p.inCopy): \(p.hits)") } } }
    _ = s.revert(r.step, g.archive); let now = s.doc.edits; let more = Set(start.keys).union(now.keys).filter { start[$0] != now[$0] && !((start[$0] ?? Data()).isEmpty && (now[$0] ?? Data()).isEmpty && $0 >= s.doc.nodes.count) }; if !more.isEmpty { fail("replaced and taken back: \(more.count) records") } }
  print("tried: \(w.tried.values.reduce(0, +)) looks, \(w.refused.values.reduce(0, +)) refused, \(bad) failed"); return bad == 0 }

/// figtool file dragtime page record [steps]   how long each step takes while the right edge of a layer is dragged, as the app does it: one step replaces the one before.
func dragTime(_ u: URL, page: Int, _ i: Int, steps: Int) throws {
  let g = try Engine(u), s = g.scene, p = try s.page(page); defer { g.stop() }; s.shown = p; var hit: Node?; func go(_ n: Node) { if n.index == i, !n.insideInstance { hit = n }; n.children.forEach(go) }; go(p); guard let n = hit else { print("not there"); return }
  try dragTime(g, n, steps)
  // Again in the same run: what the first step has to load is there by now.
  try dragTime(g, n, steps) }
/// figtool folder dragmany count [steps]   the same with a frame made here: that many instances of a card, each with a heading and lines of its own, which fill the frame.
func dragMany(_ dir: URL, _ count: Int, steps: Int) throws {
  let u = dir.appendingPathComponent("dragmany.fig"); try Blank.write(to: u); defer { try? FileManager.default.removeItem(at: u) }; let g = try Engine(u), s = g.scene, p = try s.page(0); s.shown = p; defer { g.stop() }
  func words(_ t: String, _ z: CGFloat) throws -> Node { var m = TextModel(); m.base.size = z; m.autoSize = 1; m.replace(0..<0, with: t, style: 0); return try s.createText(m, in: p, at: .zero) }
  func frame(_ kids: [Node], _ w: CGFloat, gap: CGFloat) throws -> Node { var f: Node!; _ = try s.recorded { f = try s.create("FRAME", name: "Frame", in: p, frame: CGRect(x: 0, y: 0, width: w, height: 50)) }; _ = try s.move(kids, into: f, at: 0); _ = try s.change([(f, [.flow(.direction(2)), .flow(.gap(gap)), .flow(.pads([12, 12, 12, 12])), .flow(.size(0, .fixed)), .flow(.size(1, .hug))])]); for k in f.children { _ = try s.change([(k, [.flow(.size(0, .fill))])]) }; return f }
  let main = try s.makeComponent([frame([words("Heading", 16), words("Lines of text", 12)], 320, gap: 4)]).1, list = ["design", "layer", "frame", "color", "button", "with", "a", "the", "of", "long", "short", "words", "under", "over"]; var made: [Node] = []
  for k in 0..<count { let c = try s.placeCopy(of: main.index, in: p, at: CGPoint(x: 1000, y: CGFloat(k) * 80)).1; for (j, t) in c.children.enumerated() { 
    let said: [String] = (0..<(j == 0 ? 6 : 24)).map { (i: Int) -> String in let at: Int = i * 5 + k * 3 + k / 7 * i; return list[at % list.count] }, text = said.joined(separator: " ") + " \(k)"
    _ = try s.changeText(t) { var m = try $0.textModel(t); m.replace(0..<m.chars.count, with: text, style: 0); try $0.write(t, m) } }; made.append(c) }
  let whole = try frame(made, 360, gap: 8); if let k = ProcessInfo.processInfo.environment["DRAG_KEEP"] { try s.export(from: g.archive, to: URL(fileURLWithPath: k)) }; try dragTime(g, whole, steps) }
private func dragTime(_ g: Engine, _ n: Node, _ steps: Int) throws {
  let s = g.scene, z = n.p.size ?? .zero; var texts = 0; func count(_ n: Node) { if n.p.type == "TEXT", n.insideInstance { texts += 1 }; n.children.forEach(count) }; count(n); let e = ProcessInfo.processInfo.environment; if e["DRAG_WARM"] != nil { let t = Date(); Warmth.load(Warmth.fonts(in: [n])); print(String(format: "fonts loaded in %.1f ms", Date().timeIntervalSince(t) * 1000)) }; if let v = e["DRAG_VIEW"].flatMap(Double.init) { s.glance = CGRect(x: n.pageFrame.minX - 100, y: n.pageFrame.minY - 100, width: n.pageFrame.width + 200, height: v) }; defer { s.glance = nil }
  var ms: [Double] = [], back: [Double] = [], last: Step?
  for k in 1...steps { let t = Date(); if let l = last { _ = s.revert(l, g.archive) }; let t2 = Date(); last = try s.change([(n, [.resize(CGSize(width: z.width - CGFloat(k) * z.width / CGFloat(steps * 2), height: z.height))])]); back.append(t2.timeIntervalSince(t) * 1000); ms.append(Date().timeIntervalSince(t) * 1000) }
  let l = ms.dropFirst(3).sorted(), b = back.dropFirst(3).sorted(); print(String(format: "%d texts in instances: first %.1f, usual %.1f (%.1f of it taking back), one in twenty over %.1f, slowest %.1f ms", texts, ms[0], l[l.count / 2], b[b.count / 2], l[l.count * 95 / 100], l.last!)) }
/// figtool file shows page record   an instance and what is in it, in numbers.
func showsLayer(_ u: URL, page: Int, _ i: Int) throws { let g = try Engine(u), p = try g.scene.page(page); defer { g.stop() }; g.scene.shown = p; func go(_ n: Node) { if n.index == i { sweepTold(n, 0, 3).forEach { print(String($0.prefix(150))) } } else { n.children.forEach(go) } }; go(p) }
