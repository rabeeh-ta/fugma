import Foundation
import CoreGraphics
import FigCodec

// figtool file sweep [each] [seed] [only]   every kind of change on layers of a real design, one at a time: in frames, groups, auto layout, grids, components and copies, turned, mirrored,
// 0 wide, hidden and locked ones. After each it asks: does the layer say what the file would say when it is read again? Is every frame still in order, does every group fit?
// Does one undo bring back every byte, and one redo the change? Some of the changes stay, and at the end the file is saved, opened again and compared. It says kinds, places and numbers, never words.

/// A layer and everything in it, in numbers.
func sweepTold(_ n: Node, _ deep: Int = 0, _ most: Int = 40) -> [String] {
  func f(_ v: CGFloat) -> String { let x = ((v + 0.0131) * 20).rounded() / 20; return x == 0 ? "0" : String(format: "%.2f", x) }; func l(_ v: [CGFloat]) -> String { v.map(f).joined(separator: "/") }; let t = n.p.transform ?? .identity, z = n.p.size ?? .zero, c = n.p.flow
  var o = "\(n.p.type ?? "")\(n.isGroup ? " group" : "") \(f(t.tx)),\(f(t.ty)) [\(f(t.a)) \(f(t.b)) \(f(t.c)) \(f(t.d))] \(f(z.width))x\(f(z.height)) \(n.sizing(0))/\(n.sizing(1)) hold \(n.hold(0))/\(n.hold(1))"
  o += " stack \(n.p.stack ?? 0) gap \(f(n.p.gap ?? 0)) pads \(l(n.pads)) main \(c?.alignMain ?? 0) cross \(c?.alignCross ?? 0) self \(c?.alignSelf ?? 4) wrap \(c?.wrap ?? false)"
  o += " limits \(n.limits(0).least.map(f) ?? "-") \(n.limits(0).most.map(f) ?? "-") \(n.limits(1).least.map(f) ?? "-") \(n.limits(1).most.map(f) ?? "-")\(n.p.absolute == true ? " free" : "")\(n.p.visible == false ? " hidden" : "")\(n.p.pinned == true ? " locked" : "")\(n.p.mask == true ? " mask" : "")"
  o += " opacity \(f(n.p.opacity ?? 1)) radii \(l(n.p.radii ?? [])) weight \(f(n.p.strokeWeight ?? 0)) fills \((n.p.fills ?? []).map { "\($0.type)\($0.visible)\(l($0.color))" }.joined(separator: ";")) strokes \((n.p.strokes ?? []).map { "\($0.type)\($0.visible)\(l($0.color))" }.joined(separator: ";")) effects \((n.p.effects ?? []).map { "\($0.type)\($0.visible)\(f($0.radius))" }.joined(separator: ";"))"
  if n.p.type == "TEXT" { o += " letters \(n.p.text?.count ?? 0) shown \(n.p.glyphs?.count ?? 0) size \(f(n.p.fontSize ?? 0)) last \(n.p.glyphs?.last.map { f($0.position.x) + " " + f($0.position.y) } ?? "-") auto \(c?.autoSize ?? 0)" }
  if n.p.type == "INSTANCE" { o += " of \(n.p.symbol ?? 0) \(n.p.swapped ?? 0) k \(f(n.p.factor ?? 1))" }
  return [String(repeating: " ", count: deep) + "#\(n.index) " + o] + (deep < most ? n.children.flatMap { sweepTold($0, deep + 1, most) } : [])
}
func sweepApart(_ a: [String], _ b: [String], _ most: Int = 2) -> String {
  func words(_ x: String, _ y: String) -> String { let p = x.split(separator: " "), q = y.split(separator: " "); guard p.count == q.count, p.first == q.first else { let k = Swift.zip(p, q).prefix { $0 == $1 }.count; return "\(p.prefix(2).joined(separator: " ")): \(p.dropFirst(max(k - 1, 0)).prefix(6).joined(separator: " ")) | \(q.dropFirst(max(k - 1, 0)).prefix(6).joined(separator: " "))" }
    var last = ""; return "\(p[0]) \(p[1]): " + p.indices.compactMap { i in if p[i].first?.isLetter == true, Double(p[i]) == nil { last = String(p[i]) }; return p[i] == q[i] ? nil : "\(last) \(p[i]) -> \(q[i])" }.joined(separator: ", ") }
  let d = Swift.zip(a, b).filter { $0 != $1 }; return d.prefix(most).map { words($0.0, $0.1) }.joined(separator: "\n        ") + (d.count > most ? "\n        and \(d.count - most) more" : "") + (a.count == b.count ? "" : "\n        \(a.count) and \(b.count) layers") }

final class Sweep {
  let g: Engine, s: Scene; var rng: Steady, page: Node!, pageAt = 0, only: String?
  var tried: [String: Int] = [:], refused: [String: Int] = [:], bad: [String: (count: Int, say: [String])] = [:], broken = Set<Int>(), loud = false, there0 = true, before = "", choosing = false, start: [Int: Data] = [:], ways: [(String, () throws -> (Step, (() -> String?)?))] = []
  init(_ g: Engine, _ seed: UInt64, _ only: String?) { self.g = g; s = g.scene; rng = Steady(seed); self.only = only }
  func fail(_ what: String, _ say: String) { var b = bad[what] ?? (0, []); b.count += 1; if b.say.count < 4 { b.say.append(say) }; bad[what] = b }

  /// What a layer is, as far as it matters for a change.
  func kinds(_ n: Node) -> [String] {
    var o: [String] = []; let t = n.p.transform ?? .identity, z = n.p.size ?? .zero, up = n.parent
    if n.insideInstance { o.append("in a copy") }; if n.ancestor("SYMBOL") != nil, !n.insideInstance { o.append("in a component") }
    o.append(["CANVAS": "on the page", "SECTION": "in a section"][up?.p.type ?? ""] ?? (up?.isGroup == true ? "in a group" : up?.isCombined == true ? "in a combined shape" : ["in a frame", "in a row", "in a column", "in a grid"][min(up?.p.stack ?? 0, 3)]))
    if n.p.absolute == true { o.append("free") }; if n.p.visible == false { o.append("hidden") }; if n.p.pinned == true { o.append("locked") }
    if abs(t.b) > 1e-6 || abs(t.c) > 1e-6 { o.append("turned") } else if t.a < 0 || t.d < 0 { o.append("mirrored") }; if z.width < 0.01 || z.height < 0.01, n.p.type != "LINE" { o.append("thin") }
    if n.isGroup { o.append("a group") } else if (n.p.stack ?? 0) > 0 { o.append(["", "a row", "a column", "a grid"][min(n.p.stack ?? 0, 3)] + (n.p.flow?.wrap == true ? " that wraps" : "")) } else { o.append((n.p.type ?? "").lowercased()) }
    return o }
  func every(_ n: Node, _ f: (Node) -> Void) { f(n); for k in n.children { every(k, f) } }
  /// The same with the way there: a layer of a component is there once in each of its instances.
  func each(_ n: Node, _ way: [Int] = [], _ f: (Node, [Int]) -> Void) { f(n, way); for k in n.children { each(k, way + [k.index], f) } }

  /// Runs one change, looks at it from all sides and takes it back.
  func go(_ what: String, _ n: Node, keep: Bool = false, _ f: @escaping () throws -> (Step, (() -> String?)?)) {
    if choosing { ways.append((what, f)); return }
    if let only, !what.contains(only) { return }
    func there(_ n: Node) -> Bool { var k = n; while let q = k.parent { if !q.children.contains(where: { $0 === k }) { return false }; k = q }; return k === page }
    if !there(n) { if there0 { fail("a layer is another object now", "\(kinds(n).joined(separator: ", ")) #\(n.index) page \(pageAt) after \(before)") }; there0 = false; return }; there0 = true; before = what
    /// The layer of the page that this one is in, and what is new on the page.
    var root = n; while let q = root.parent, q !== page { root = q }; let there = Set(page.children.map(\.index)); func told(_ p: Node) -> [String] { ["page " + p.children.map { "\($0.index)" }.joined(separator: "/")] + p.children.filter { $0.index == root.index || !there.contains($0.index) }.flatMap { sweepTold($0) } }
    let edits = s.doc.edits, was = told(page), tag = "\(what) | \(kinds(n).joined(separator: ", "))"; tried[what, default: 0] += 1
    var frames: [[Int]: Bool] = [:]; each(page) { k, way in if (k.p.stack ?? 0) > 0 { frames[way] = Solver.agrees(k) } else if k.isGroup, !k.insideInstance { frames[way] = s.fits(k) } }; var all: [Int: Bool] = [:]; for (way, ok) in frames { if let i = way.last { all[i] = (all[i] ?? true) && ok } }     // for layers that went elsewhere
    let r: (Step, (() -> String?)?), clock = Date(); do { r = try f(); if loud { print(String(format: "%@: %.1f ms", what, Date().timeIntervalSince(clock) * 1000)) } } catch let e as Refusal { refused["\(what): \(e.message)", default: 0] += 1
      if s.doc.edits.filter({ !$0.value.isEmpty || edits[$0.key] != nil }) != edits { fail("refused, but something changed", tag) }; if told(page) != was { fail("refused, but it looks different", tag + "\n        " + sweepApart(was, told(page))) }; return
    } catch { fail("stopped with an error", tag + " #\(n.index) page \(pageAt) \(error)"); return }
    while s.catchUp(for: 1) {}; s.renewed = []; let now = told(page); if loud { print("== \(what): \(s.doc.edits.count) records changed\n        " + sweepApart(was, now, 60)) }; let id = "#\(n.index) page \(pageAt)"
    if let say = r.1?() { fail("rule: " + what, "\(tag) \(id): \(say)") }
    if let q = try? s.page(pageAt) { let read = told(q); if read != now { fail("shown and written differ", "\(tag) \(id)\n        " + sweepApart(now, read)) }
      /// What is in a hidden layer is put in order only when it is shown.
      func seen(_ n: Node) -> Bool { var u: Node? = n; while let q = u { if q.p.visible == false { return false }; u = q.parent }; return true }
      each(page) { k, way in guard frames[way] ?? all[k.index] == true, !broken.contains(k.index), seen(k) else { return }; if (k.p.stack ?? 0) > 0 { if let o = Solver.off(k) { if loud { print(Solver.show(k).replacingOccurrences(of: "'[^']*'", with: "", options: .regularExpression)); var u = k.parent; while let q = u, q !== page { print("      in #\(q.index) \(q.p.type ?? "") \(q.p.size ?? .zero) stack \(q.p.stack ?? 0) k \(q.p.factor ?? 1)"); u = q.parent } }; fail("a frame is out of order", "\(tag) \(id): \(kinds(k).joined(separator: ", ")) #\(k.index) \(o)") } } else if k.isGroup, !s.fits(k) { fail("a group doesn’t fit", "\(tag) \(id): #\(k.index)") } } }
    let after = s.doc.edits, back = s.revert(r.0, g.archive); while s.catchUp(for: 1) {}; s.renewed = []
    func same(_ a: [Int: Data], _ b: [Int: Data]) -> [Int] { Set(a.keys).union(b.keys).filter { i in let x = a[i], y = b[i]; if x == y { return false }; return !((x ?? Data()).isEmpty && (y ?? Data()).isEmpty && i >= s.doc.nodes.count) } }
    let left = same(edits, s.doc.edits); if !left.isEmpty { fail("undo leaves something", "\(tag) \(id): \(left.count) records, first #\(left[0]) \(left[0] < s.heads.count ? s.kind(left[0]) : "") \(edits[left[0]] == nil ? "untouched before" : "") \(s.fieldsApart(left[0], edits[left[0]], s.doc.edits[left[0]]))") }
    let old = told(page); if old != was { fail("undo looks different", "\(tag) \(id)\n        " + sweepApart(was, old)) }
    let again = s.revert(back, g.archive); while s.catchUp(for: 1) {}; s.renewed = []; let more = same(after, s.doc.edits); if !more.isEmpty { fail("redo is not the change", "\(tag) \(id): \(more.count) records, \(s.fieldsApart(more[0], after[more[0]], s.doc.edits[more[0]]))") }
    let redone = told(page); if redone != now { fail("redo looks different", "\(tag) \(id)\n        " + sweepApart(now, redone)) }
    if !keep { _ = s.revert(again, g.archive); while s.catchUp(for: 1) {}; s.renewed = [] } }

  // MARK: What a designer does
  func way(_ n: Node, _ f: @autoclosure () throws -> Step, _ rule: (() -> String?)? = nil) rethrows -> (Step, (() -> String?)?) { (try f(), rule) }
  func num(_ v: CGFloat) -> String { String(format: "%.3f", v) }
  func box(_ r: CGRect) -> String { "\(num(r.minX)),\(num(r.minY)) \(num(r.width))x\(num(r.height))" }
  func far(_ a: CGRect, _ b: CGRect, _ d: CGFloat = 0.02) -> Bool { !(abs(a.minX - b.minX) < d && abs(a.minY - b.minY) < d && abs(a.width - b.width) < d && abs(a.height - b.height) < d) }

  /// False for a layer that another change has made anew since it was picked.
  @discardableResult func all(on n: Node) -> Bool {
    var top = n; while let q = top.parent { guard q.children.contains(where: { $0 === top }) else { return false }; top = q }; guard top === self.page else { return false }; let s = self.s, page = self.page!
    let z = n.p.size ?? .zero, t = n.p.transform ?? .identity, f = n.pageFrame, up = n.parent!, seated: Bool = { var k = n; while let q = k.parent { if q.arranges, k.p.absolute != true { return true }; guard q.isBundle else { break }; k = q }; return false }()
    func edit(_ w: String, _ e: [Edit], _ rule: (() -> String?)? = nil) { go(w, n) { (try s.change([(n, e)]), rule) } }
    if !seated { edit("move", [s.shifted(n, CGPoint(x: 10, y: -7))]) { [self] in let q = f.offsetBy(dx: 10, dy: -7); return far(n.pageFrame, q) ? "\(box(n.pageFrame)) not \(box(q))" : nil } }
    edit("wider", [.resize(CGSize(width: z.width + 13, height: z.height))]); edit("smaller", [.resize(CGSize(width: z.width * 0.6, height: z.height * 0.5))]); edit("twice as large", [.resize(CGSize(width: z.width * 2, height: z.height * 2))]); edit("0 wide", [.resize(CGSize(width: 0, height: z.height))])
    if !seated { let m = CGPoint(x: z.width / 2, y: z.height / 2).applying(t); func turn(_ a: CGFloat) -> CGAffineTransform { t.concatenating(.init(translationX: -m.x, y: -m.y)).concatenating(.init(rotationAngle: a)).concatenating(.init(translationX: m.x, y: m.y)) }
      edit("turn", [.transform(turn(0.5))]); edit("a quarter turn", [.transform(turn(.pi / 2))]) }
    edit("mirror", [.transform(CGAffineTransform(a: -1, b: 0, c: 0, d: 1, tx: z.width, ty: 0).concatenating(t))])
    edit("hide or show", [.visible(n.p.visible == false)]); edit("lock", [.look(.pinned(n.p.pinned != true))]); edit("fade", [.opacity(0.4)]); edit("stroke", [.paint(.strokes, .add), .strokeWeight(3), .look(.side(2))]); edit("corners", [.radius(9)])
    if n.p.type != "TEXT" { edit("lock proportions", [.look(.locked(true))]); go("proportions, then wider", n) { (try s.recorded { _ = try s.change([(n, [.look(.locked(true))])]); _ = try s.change([(n, [.resize(CGSize(width: z.width * 1.5, height: z.height))])]) }, { [self] in let q = n.p.size ?? .zero; return z.width > 1 && z.height > 1 && abs(q.width / q.height - z.width / z.height) > 0.02 * (z.width / z.height) ? "\(num(q.width))x\(num(q.height)) from \(num(z.width))x\(num(z.height))" : nil }) } }
    for (a, h) in ["min", "center", "max", "stretch", "scale"].enumerated() { edit("hold " + h, [.flow(.hold(across: a, down: a))]) }
    for d in 0...1 { let w = d == 0 ? "width" : "height"; for q in n.sizings(d) where q != n.sizing(d) { edit("\(w) \(q)", [.flow(.size(d, q))]) }; if n.takesLimits { edit("least \(w)", [.flow(.limits(d, least: ((d == 0 ? z.width : z.height) * 1.3).rounded(.up), most: nil))]); edit("most \(w)", [.flow(.limits(d, least: nil, most: max(((d == 0 ? z.width : z.height) * 0.7).rounded(), 1)))]) } }
    if (up.p.stack ?? 0) > 0 { edit(n.p.absolute == true ? "back in line" : "out of line", [.flow(.absolute(n.p.absolute != true))]) { [self] in n.p.absolute == true && far(n.pageFrame, f) ? "moved: \(box(n.pageFrame)) not \(box(f))" : nil } }
    if (n.p.stack ?? 0) > 0 {
      edit("no auto layout", [.flow(.direction(0))]); edit("across", [.flow(.direction(1))]); edit("down", [.flow(.direction(2))]); edit("grid", [.flow(.grid)]); edit("gap", [.flow(.gap((n.p.gap ?? 0) + 5))]); edit("negative gap", [.flow(.gap(-12))]); edit("padding", [.flow(.pads([20, 3, nil, 8]))])
      for a in 0...2 { edit("align \(a)", [.flow(.align(main: a, cross: 2 - a))]) }; edit("wrap", [.flow(.wrap(n.p.flow?.wrap != true))]); edit("auto gap", [.flow(.between(true))]); edit("evenly", [.flow(.auto(.evenly))]); edit("first on top", [.flow(.reversed(n.p.flow?.reversed != true))]); edit("strokes count", [.strokeWeight(4), .paint(.strokes, .add), .flow(.borders(n.p.flow?.borders != true))])
    } else if n.p.type == "FRAME", !n.isGroup { edit("auto layout", [.flow(.start)]) }
    if up.isGrid, n.p.absolute != true { edit("two columns", [.flow(.span(rows: nil, columns: 2))]); edit("two rows", [.flow(.span(rows: 2, columns: nil))]); edit("one cell", [.flow(.span(rows: 1, columns: 1))]); edit("end of the cell", [.flow(.cellSide(across: 2, down: 1))]) }
    if n.isGrid, !n.insideInstance { for c in [1, 3, 5] { edit("\(c) columns", [.flow(.columns(c))]) }; edit("2 rows", [.flow(.rows(2))]); edit("rows come and go", [.flow(.autoRows(!n.gridAutoRows))]); edit("in order or not", [.flow(.flowing(!n.gridFlows))]); edit("gaps", [.flow(.gridGap(row: 7, column: 3))]); edit("a track", [.flow(.track(row: false, 0, .fixed, 77))])
      go("add a row", n) { (try s.addTrack(rows: true, at: 1, of: n), nil) }; go("add a column", n) { (try s.addTrack(rows: false, at: 0, of: n), nil) }; if n.gridColumns.count > 1 { go("take a column out", n) { (try s.removeTracks([0], rows: false, of: n), nil) }; go("move a column", n) { (try s.moveTracks([0], rows: false, to: n.gridColumns.count, of: n).step, nil) } }; if n.gridRows.count > 1 { go("take a row out", n) { (try s.removeTracks([0], rows: true, of: n), nil) } } }
    if n.p.type == "TEXT" { func words(_ w: String, _ c: TextChange) { go("text " + w, n) { (try s.changeTexts([n]) { _ in c }, nil) } }
      words("size", .size((n.p.fontSize ?? 12) + 3)); words("line height", .line(.init(150, 2))); words("letters apart", .spacing(.init(5, 2))); words("upper case", .textCase(1)); words("centered", .alignH(1)); words("bottom", .alignV(2)); for a in 0...2 { words("sizing \(a)", .autoSize(a)) }; words("dots", .truncate(true)); words("two lines", .maxLines(2)); words("list", .list(2)); words("trim", .trim(true)); words("paragraphs", .paragraphGap(8))
      go("text words", n) { var m = try s.textModel(n); m.replace(0..<0, with: "More ", style: m.ids.first ?? 0); let q = m; return (try s.changeText(n) { try $0.write(n, q) }, nil) } }
    guard !n.insideInstance else { return true }
    go("delete", n) { (try s.delete([n]), nil) }
    go("duplicate", n) { let (st, l) = try s.duplicate([n], by: CGPoint(x: 30, y: 20)); return (st, { [self] in guard let c = l.first else { return "no copy" }; let q = f.offsetBy(dx: 30, dy: 20); return !seated && far(c.pageFrame, q) && c.parent === up ? "\(box(c.pageFrame)) not \(box(q))" : nil }) }
    for (u, a) in [(true, false), (false, false), (true, true), (false, true)] { go("order \(u) \(a)", n) { (try s.reorder([n], up: u, all: a), nil) } }
    let mates = up.children.filter { $0.p.size != nil }, i = mates.firstIndex { $0 === n } ?? 0, two = [n] + (mates.indices.contains(i + 1) ? [mates[i + 1]] : [])
    func stays(_ l: [Node]) -> (() -> String?) { let was = l.map { ($0, $0.toPage, $0.p.size ?? .zero) }; return { [self] in for (k, t, z) in was { let q = k.toPage, y = k.p.size ?? .zero; if abs(q.a - t.a) + abs(q.b - t.b) + abs(q.c - t.c) + abs(q.d - t.d) > 1e-4 || abs(q.tx - t.tx) + abs(q.ty - t.ty) > 0.05 || abs(y.width - z.width) + abs(y.height - z.height) > 0.05 { return "#\(k.index) went from \(num(t.tx)),\(num(t.ty)) \(num(z.width))x\(num(z.height)) to \(num(q.tx)),\(num(q.ty)) \(num(y.width))x\(num(y.height))" } }; return nil } }
    let free = !seated
    go("group", n) { let k = stays(two); return (try s.group(two, frame: false).0, free ? k : nil) }; go("frame selection", n) { let k = stays(two); return (try s.group(two, frame: true).0, free ? k : nil) }
    go("group and ungroup", n) { let k = stays(two); return (try s.recorded { let q = try s.group(two, frame: false).1; _ = try s.ungroup([q]) }, free ? k : nil) }
    if n.hasChildren, n.p.type == "FRAME" { go("ungroup", n) { let k = stays(n.children.filter { $0.p.visible != false && $0.p.size != nil }); return (try s.ungroup([n]).0, free ? k : nil) }; if s.canFit(n) { go("fit to contents", n) { let k = stays(n.children.filter { $0.p.visible != false }); return (try s.fit([n]), (n.p.stack ?? 0) == 0 && free ? k : nil) } } }
    if let h = mates.first(where: { $0 !== n && s.holds($0) && !$0.isGroup && $0.p.type != "INSTANCE" }) { go("into a neighbor", n) { let k = stays([n]); return (try s.move([n], into: h, at: h.children.count), (h.p.stack ?? 0) == 0 && free ? k : nil) } }
    go("onto the page", n) { let k = stays([n]); return (try s.move([n], into: page, at: page.children.count), n.sizing(0) == .fixed && n.sizing(1) == .fixed ? k : nil) }
    go("copy and paste", n) { let c = try s.copied([n]); let r = try s.paste(c, into: page, above: nil) { $0.concatenating(.init(translationX: 5, y: 5)) }; return (r.0, { [self] in guard let q = r.1.first else { return "nothing pasted" }; return far(q.pageFrame, f.offsetBy(dx: 5, dy: 5)) ? "\(box(q.pageFrame)) not \(box(f))" : nil }) }
    if s.unscalable(n) == nil { go("scale", n) { let r = try s.scale([n], by: 1.5, about: CGPoint(x: f.minX, y: f.minY)); return (r.0, { [self] in guard let n = r.1.first else { return "gone" }; let q = CGRect(x: f.minX, y: f.minY, width: f.width * 1.5, height: f.height * 1.5); return free && far(n.pageFrame, q, 0.6) && n.parent === up ? "\(box(n.pageFrame)) not \(box(q))" : nil }) } }
    if two.count > 1, two.allSatisfy({ s.shiftable($0) }) { go("two at once, twice as large", n) { let l = two.map { k in (k, [Edit.resize(CGSize(width: (k.p.size?.width ?? 0) * 2, height: (k.p.size?.height ?? 0) * 2))]) }; return (try s.change(l), nil) } }
    return true }
}
/// What a written file says about the layers nobody touched. They are there byte for byte, but for copies of a component that changed: those say what it has become, and lose what was worked out for the old one.
func untouched(_ s: Scene, _ e: Scene) throws -> (other: [String], known: [String: Int], gone: Int) {
  var now: [UInt64: Int] = [:]; for (k, h) in e.heads.enumerated() { now[h.guid] = k }; var other: [String] = [], gone = 0, known: [String: Int] = [:]; let edited = s.editedForTests()
  for k in s.doc.nodes.indices where s.doc.edits[k] == nil { guard let j = now[s.heads[k].guid] else { gone += 1; continue }; let a = s.doc.message.subdata(in: s.doc.nodes[k]), b = e.doc.message.subdata(in: e.doc.nodes[j]); if a == b { continue }
    if s.kind(k) == "INSTANCE" { for r in try s.apartForTests(a, b, edited: edited) { if r.hasPrefix("?") { other.append("#\(k) \(r)") } else { known[r, default: 0] += 1 } } } else { other.append("#\(k) \(s.kind(k))") } }
  return (other, known, gone) }
/// figtool file chain [steps] [seed]   one change after the other, any of them on any layer, with the file saved and opened again in between. Then everything is taken back, and done again.
func chain(_ u: URL, steps: Int, seed: UInt64) throws -> Bool {
  setvbuf(stdout, nil, _IOLBF, 0); let g = try Engine(u), w = Sweep(g, seed, nil), s = g.scene; defer { g.stop() }; let start = s.doc.edits, tmp = FileManager.default.temporaryDirectory.appendingPathComponent("chain-\(getpid()).fig"); defer { try? FileManager.default.removeItem(at: tmp) }
  var pages: [Int] = [], bad = 0, done: [(String, Step, [String])] = [], refused = 0; func fail(_ t: String) { bad += 1; if bad < 25 { print("FAIL", t) } }
  for i in s.pages.indices { let n = s.everything(in: s.pages[i]).count; if n > 3, n < 6000 { pages.append(i) } }; if let v = ProcessInfo.processInfo.environment["SWEEP_PAGE"].flatMap({ Int($0) }) { pages = [v] }; guard let i = w.rng.pick(pages) else { print("no page to work on"); return true }
  let p = try s.page(i); s.shown = p; w.page = p; w.pageAt = i; w.choosing = true
  /// Layers get other numbers when a file is opened again.
  func bare(_ n: Node) -> [String] { sweepTold(n).map { l in var l = l; if let a = l.firstIndex(of: "#"), let b = l[a...].firstIndex(of: " ") { l.removeSubrange(a..<b) }; if let r = l.range(of: " of ") { let k = l.range(of: " k ").map { String(l[$0.lowerBound...]) } ?? ""; l = String(l[..<r.lowerBound]) + k }; return l } }
  func settle() { while s.catchUp(for: 1) {}; s.renewed = [] }
  func saved(_ at: String) throws { try s.export(from: g.archive, to: tmp); let e = try Engine(tmp); defer { e.stop() }; let q = try e.scene.page(i), a = bare(p), b = bare(q); if a != b { fail("\(at): saved and opened again it is another page\n        " + sweepApart(a, b)) }
    // What nobody touched is there byte for byte.
    let (other, known, gone) = try untouched(s, e.scene)
    if !known.isEmpty { print("  \(at): copies follow their component: " + known.sorted { $0.key < $1.key }.map { "\($0.value) x \($0.key)" }.joined(separator: "; ")) }
    if !other.isEmpty || gone > 0 { fail("\(at): \(other.count) differences in layers nobody touched, \(gone) are gone: " + other.prefix(6).joined(separator: " | ")) }; if e.scene.doc.blobs.count < s.doc.blobs.count { fail("\(at): outlines are missing") }; withExtendedLifetime(e) {} }
  let first = sweepTold(p); try saved("before anything")
  for k in 1...steps { var l: [Node] = []; w.every(p) { if $0 !== p, $0.p.size != nil { l.append($0) } }; guard let n = w.rng.pick(l) else { break }; w.ways = []; w.all(on: n); guard let (what, f) = w.rng.pick(w.ways) else { continue }
    let tag = "\(k) \(what) | \(w.kinds(n).joined(separator: ", ")) #\(n.index)", was = s.doc.edits
    do { let st = try f().0; settle(); let now = sweepTold(p); done.append((tag, st, now)); let q = sweepTold(try s.page(i)); if q != now { fail("\(tag): shown and written differ\n        " + sweepApart(now, q)) } } catch let e as Refusal { refused += 1; _ = e; if s.doc.edits.filter({ !$0.value.isEmpty }) != was.filter({ !$0.value.isEmpty }) { fail("\(tag): refused, but something changed") } } catch { fail("\(tag): \(error)") }
    if k % 20 == 0 { try saved(tag) } }
  let end = s.doc.edits; func same(_ a: [Int: Data], _ b: [Int: Data]) -> Bool { a.filter { !$0.value.isEmpty || $0.key < s.doc.nodes.count } == b.filter { !$0.value.isEmpty || $0.key < s.doc.nodes.count } }
  var back: [(String, Step, [String])] = []; for (k, d) in done.enumerated().reversed() { let r = s.revert(d.1, g.archive); settle(); back.append((d.0, r, d.2)); let want = k == 0 ? first : done[k - 1].2, now = sweepTold(p); if now != want { fail("taking back \(d.0)\n        " + sweepApart(want, now)); break } }
  if back.count == done.count { if !same(s.doc.edits, start) { fail("everything taken back, but the file isn’t as it was") }; if s.doc.hasChanges { fail("it still counts as changed") } }
  for (t, r, want) in back.reversed() { _ = s.revert(r, g.archive); settle(); let now = sweepTold(p); if now != want { fail("doing again \(t)\n        " + sweepApart(want, now)); break } }; if back.count == done.count, !same(s.doc.edits, end) { fail("done again, but the file is another one") }; try saved("at the end"); if let o = ProcessInfo.processInfo.environment["CHAIN_OUT"] { try s.export(from: g.archive, to: URL(fileURLWithPath: o)) }
  print("chain on page \(i), seed \(seed): \(done.count) changes, \(refused) refused, \(bad) failed"); return bad == 0 }
/// figtool file carry [count] [seed]   layers of a real design pasted into the same file, onto another page and into an empty one: they have to say the same there, also after saving.
func carry(_ u: URL, count: Int, seed: UInt64) throws -> Bool {
  setvbuf(stdout, nil, _IOLBF, 0); let g = try Engine(u), s = g.scene, w = Sweep(g, seed, nil), dir = FileManager.default.temporaryDirectory, empty = dir.appendingPathComponent("carry-\(getpid()).fig"), out = dir.appendingPathComponent("carried-\(getpid()).fig"); defer { g.stop(); for x in [empty, out] { try? FileManager.default.removeItem(at: x) } }
  try Blank.write(to: empty); let h = try Engine(empty), e = h.scene, home = try e.page(0); defer { h.stop() }; e.shown = home; var bad = 0, tried = 0, no: [String: Int] = [:]
  func bare(_ n: Node) -> [String] { sweepTold(n).enumerated().map { k, l in var l = l; if let a = l.firstIndex(of: "#"), let b = l[a...].firstIndex(of: " ") { l.removeSubrange(a..<b) }; if let r = l.range(of: " of ") { let k = l.range(of: " k ").map { String(l[$0.lowerBound...]) } ?? ""; l = String(l[..<r.lowerBound]) + k }
    // Where it stands, and what only its frame gave it, is another matter.
    if k == 0 { l = l.replacingOccurrences(of: "[0-9.,-]+ \\[[^\\]]*\\]", with: "", options: .regularExpression) }; return l } }
  let only = ProcessInfo.processInfo.environment["SWEEP_NODE"]
  func apart(_ t: String, _ n: Node, _ a: [String], _ b: [String]) { if only != nil { print("== \(t)"); a.forEach { print("  a", $0.prefix(150)) }; b.forEach { print("  b", $0.prefix(150)) } }; if a != b { bad += 1; if bad < 25 { print("FAIL \(t): \(w.kinds(n).joined(separator: ", ")) #\(n.index)\n        " + sweepApart(a, b)) } } }
  let start = Date(); for i in s.pages.indices where s.everything(in: i).count > 3 && s.everything(in: i).count < 6000 && Date().timeIntervalSince(start) < 100 { s.trim(); let p = try s.page(i); s.shown = p; w.page = p; var l: [Node] = []; w.every(p) { if $0 !== p, !$0.insideInstance, $0.p.size != nil, s.canCopy($0) { l.append($0) } }
    let only = ProcessInfo.processInfo.environment["SWEEP_NODE"].flatMap { Int($0) }; if let only { l = l.filter { $0.index == only } }
    for _ in 0..<count { guard let n = w.rng.pick(l) else { break }; tried += 1; let say = bare(n)
      do { let c = try s.copied([n]); let r = try s.paste(c, into: p, above: nil) { $0.concatenating(.init(translationX: 40, y: 40)) }; if let q = r.1.first { apart("in the same file", n, say, bare(q)) }; _ = s.revert(r.0, g.archive)
        let c2 = try s.parcel(s.copied([n]), g.archive), r2 = try e.paste(c2, into: home, above: nil, h.archive) { $0 }; if let q = r2.1.first { apart("in another file", n, say, bare(q)); try e.export(from: h.archive, to: out); let again = try Engine(out); defer { again.stop() }; let q2 = try again.scene.page(0).children.last!; apart("in another file, opened again", n, bare(q), bare(q2)); withExtendedLifetime(again) {} }; _ = e.revert(r2.0, h.archive) }
      catch let x as Refusal { no[x.message, default: 0] += 1 } catch { bad += 1; print("FAIL \(w.kinds(n).joined(separator: ", ")) #\(n.index): \(error)") } } }
  print("carried \(tried) layers, refused \(no), \(bad) failed"); return bad == 0 }
extension Scene { func shiftable(_ n: Node) -> Bool { obstacle(n) == nil } }

func sweep(_ u: URL, each: Int, seed: UInt64, only: String?) throws -> Bool {
  setvbuf(stdout, nil, _IOLBF, 0); let g = try Engine(u), w = Sweep(g, seed, only), s = g.scene; defer { g.stop() }
  let most = Int(ProcessInfo.processInfo.environment["SWEEP_LAYERS"] ?? "") ?? 3000, end = Date().addingTimeInterval(Double(ProcessInfo.processInfo.environment["SWEEP_TIME"] ?? "") ?? 600), start = s.doc.edits
  let pages = ProcessInfo.processInfo.environment["SWEEP_PAGE"].flatMap { Int($0) }.map { [$0] } ?? Array(s.pages.indices)
  for i in pages where Date() < end { s.trim(); let p = try s.page(i); s.shown = p; w.page = p; w.pageAt = i; var by: [String: [Node]] = [:], n = 0; w.every(p) { k in guard k !== p, k.p.size != nil else { return }; n += 1; for t in w.kinds(k) + [w.kinds(k).joined(separator: ", ")] { by[t, default: []].append(k) } }
    // Grids are rare in files, so some frames become one first, with layers that take several cells or fill them. Then only those are tried.
    if ProcessInfo.processInfo.environment["SWEEP_GRID"] != nil { var l: [Node] = []; w.every(p) { if $0 !== p, !$0.insideInstance, $0.p.type == "FRAME", !$0.isGroup, (2...12).contains($0.children.count), s.obstacle($0) == nil, !s.isVariantSet($0) { l.append($0) } }
      for k in 0..<12 { guard let f = w.rng.pick(l), !f.isGrid else { continue }; do { _ = try s.change([(f, [.flow(.grid), .flow(.columns(1 + k % 4))])]); if let c = w.rng.pick(f.children.filter { $0.p.absolute != true }) { _ = try? s.change([(c, [.flow(.span(rows: k % 2 + 1, columns: 2))])]); _ = try? s.change([(c, [.flow(.size(0, .fill))])]) }; if k % 3 == 0 { _ = try? s.change([(f, [.flow(.flowing(false))])]) } } catch let e as Refusal { print("  no grid: \(e.message)") } catch { print("FAIL no grid", error) } }
      while s.catchUp(for: 1) {}; s.renewed = []; by = [:]; w.every(p) { k in guard k !== p, k.p.size != nil, k.isGrid || k.parent?.isGrid == true else { return }; for t in w.kinds(k) + [w.kinds(k).joined(separator: ", ")] { by[t, default: []].append(k) } }; w.start = s.doc.edits }
    // One layer alone, with everything a change does to it and what is around it.
    if let q = ProcessInfo.processInfo.environment["SWEEP_NODE"].flatMap({ Int($0) }) { var hit: Node?; w.every(p) { if $0.index == q, hit == nil || hit!.insideInstance && !$0.insideInstance { hit = $0 } }; guard let hit else { continue }; w.loud = true; var u: Node? = hit; while let q = u, q !== p { print("#\(q.index) \(q.p.type ?? "") \(q.p.size ?? .zero) stack \(q.p.stack ?? 0) \(q.sizing(0))/\(q.sizing(1)) \(q.insideInstance ? "in a copy" : "") \(q.p.visible == false ? "hidden" : "") in order \((q.p.stack ?? 0) == 0 || Solver.agrees(q))"); u = q.parent }; w.all(on: hit); break }
    guard n > 0 else { continue }; if n > most { print("page \(i): \(n) layers, left out"); continue }
    var l: [Node] = [], seen = Set<ObjectIdentifier>(); for t in by.keys.sorted() { for _ in 0..<each { if let k = w.rng.pick(by[t]!), seen.insert(ObjectIdentifier(k)).inserted { l.append(k) } } }
    let t = Date(); var done = 0; for k in l where Date() < end { if w.all(on: k) { done += 1 } }
    print("page \(i): \(n) layers, \(done) of \(l.count) tried in \(Int(Date().timeIntervalSince(t))) s") }
  if s.doc.edits.filter({ !$0.value.isEmpty }) != (w.start.isEmpty ? start : w.start.filter { !$0.value.isEmpty }) { print("FAIL something is left at the end") }
  print("tried: " + w.tried.sorted { $0.key < $1.key }.map { "\($0.key) \($0.value)" }.joined(separator: ", ")); print("refused:"); for (k, v) in w.refused.sorted(by: { $0.key < $1.key }) { print("  \(v) \(k)") }
  for (k, v) in w.bad.sorted(by: { $0.key < $1.key }) { print("FAIL \(k): \(v.count)"); v.say.forEach { print("      " + $0) } }
  return w.bad.isEmpty }

/// figtool file combinedsurvey : the size combined shapes have in a file, against the box of what they make together and the box of their layers.
func combinedSurvey(_ u: URL) throws {
  let g = try Engine(u), s = g.scene; defer { g.stop() }; var n = [String: Int](), say: [String] = []; let all = s.heads.indices.filter { s.kind($0) == "BOOLEAN_OPERATION" }
  for i in all { let q = try s.layer(i); guard let z = q.p.size, !q.children.isEmpty else { continue }; let r = s.combined(q).boundingBoxOfPath, b = q.children.reduce(CGRect.null) { $0.union(CGRect(origin: .zero, size: $1.p.size ?? .zero).applying($1.p.transform ?? .identity)) }
    func same(_ a: CGRect, _ d: CGFloat) -> Bool { !a.isNull && !a.isInfinite && abs(a.minX) < d && abs(a.minY) < d && abs(a.width - z.width) < d && abs(a.height - z.height) < d }
    let k = "\(s.operation(q)): \(same(r, 0.02) ? "outline within 0.02" : same(r, 0.1) ? "outline within 0.1" : same(r, 0.6) ? "outline within 0.6" : "not the outline"), \(same(b, 0.05) ? "box of the layers" : "not the box of the layers")"; n[k, default: 0] += 1
    if !same(r, 0.1), say.count < 14 { say.append("#\(i) \(s.operation(q)) \(z) outline \(r) layers \(b) \(q.children.map { "\($0.p.type ?? "") \($0.p.visible != false) \($0.p.strokeWeight ?? 0) \(($0.p.strokes ?? []).count) \(($0.p.fills ?? []).count)" })") } }
  for (k, v) in n.sorted(by: { $0.key < $1.key }) { print(v, k) }; say.forEach { print($0) } }
