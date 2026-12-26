import Foundation
import CoreGraphics
import FigCodec

/// A design with components in components, variables with two modes and styles, and a judge for every change made in it: what is written about instances is
/// what real files hold (see `PartsCheck`), the window shows what is written, one undo brings back every byte, and the file is the same after it was opened again.
final class PartsBench {
  let k: PartsKit, s: Scene, g: Engine, p: Node; private(set) var last: Step?, refused: [String] = [], nothing: [String] = [], known: [String: [String]]; var j: PartsCheck { PartsCheck(s) }
  init(_ name: String, _ dir: URL) throws { k = try PartsKit(name, dir); s = k.s; g = k.g; p = k.p; known = [:] }
  /// While a component is changed the records of its instances wait: they are brought up to date when the file is written.
  var lags = false
  /// What is there now counts as known.
  func settle() { known = j.faults() }
  func news(_ q: PartsCheck) -> [String] { q.faults().filter { known[$0.key] != $0.value }.map { "\($0.key): \($0.value.joined(separator: "; "))" }.sorted() }
  func ties(_ n: Node) -> String { j.ties(n) }
  /// The page as the window has it once it caught up with the modes in force.
  func tell() -> String { Relook.all(s, p); return k.now + ties(p) }
  /// One change, looked at from all sides. A change that is refused has to leave everything as it was.
  @discardableResult func one(_ w: String, open: Bool = true, keep: Bool = false, quiet: Bool = false, check: Node? = nil, _ f: () throws -> Step) throws -> Bool {
    let a = j.bytes(), t = tell(); let st: Step
    do { st = try f() } catch FigError.truncated { return false } catch { refused.append("\(w): \((error as? Refusal)?.message ?? "\(error)")"); let b = j.bytes(); k.check(w + ": refused without a trace", a == b && error is Refusal, "\(error) " + j.apart(a, b)); return false }
    let b = j.bytes(), u = tell(), q = try s.page(0); try s.rebuild(q); let v = PartsKit.text(q, s) + ties(q); if !quiet, a == b { nothing.append(w) }
    k.check(w + ": shown as written", u == v, "\n" + PartsKit.apart(v, u)); let l = lags ? [] : news(j); k.check(w + ": the instances are written as in real files", l.isEmpty, "\n    " + l.prefix(4).joined(separator: "\n    "))
    if open { try again(w, u) }
    if let n = check { try reset(w, n) }
    let back = s.revert(st, g.archive), c = j.bytes(), x = tell(); k.check(w + ": one undo", a == c, j.apart(a, c) + " touched: \(a.keys.filter { a[$0] != c[$0] }.map(st.touches))"); k.check(w + ": undone in the window", t == x, "\n" + PartsKit.apart(x, t))
    let more = s.revert(back, g.archive), d = j.bytes(), y = tell(); k.check(w + ": done again", b == d, j.apart(b, d)); k.check(w + ": done again in the window", u == y, "\n" + PartsKit.apart(y, u))
    last = more; if !keep { _ = s.revert(more, g.archive) }; return true }
  func again(_ w: String, _ u: String, _ more: (Engine, Node) throws -> Void = { _, _ in }) throws {
    let o = k.dir.appendingPathComponent("again.fig"); defer { try? FileManager.default.removeItem(at: o) }; try s.export(from: g.archive, to: o); let e = try Engine(o); defer { e.stop() }; let q = try e.scene.page(0); e.scene.shown = q
    _ = PartsKit.text(q, e.scene); try e.scene.rebuild(q); let j = PartsCheck(e.scene), v = PartsKit.text(q, e.scene) + j.ties(q); k.check(w + ": the same after opening again", u == v, "\n" + PartsKit.apart(v, u))
    let l = news(j); k.check(w + ": written as in real files after opening again", l.isEmpty, "\n    " + l.prefix(4).joined(separator: "\n    ")); try more(e, q) }
  /// Everything that an instance says about itself, but for its name, its size and where it stands, is listed as a change and can be taken back.
  private func reset(_ w: String, _ n: Node) throws {
    let l = s.differences(n); guard !l.isEmpty else { let left = j.own(n); k.check(w + ": every change is listed", left.isEmpty, "\(left)"); return }
    do { let st = try s.reset(n, l), left = j.own(n), bad = j.faults(n.index); k.check(w + ": all changes taken back", left.isEmpty && bad.isEmpty, "\(left) \(bad)"); _ = s.revert(st, g.archive) } catch let e as Refusal { refused.append("\(w), then reset: \(e.message)") } }
  func kid(_ n: Node, _ path: String...) -> Node { var n = n; for x in path { n = n.children.first { $0.p.name == x } ?? n }; return n }
}

/// figtool folder partscheck [words]: every change to an instance, on instances of many kinds. With words, only cells whose name has them all (", " gives all of them); and what was refused is told.
func partsCheck(_ dir: URL, _ only: [String]) throws -> Bool {
  let b = try PartsBench("partscheck", dir), k = b.k, s = b.s, p = b.p, m = s.modes
  // Variables: numbers and colors with two modes, and colors that lead to another collection.
  let base = try m.addSet("Base", modes: ["Value"]).1, set = try m.addSet("Theme", modes: ["Light", "Dark"]).1, dark = m.modes(of: set)[1].id
  let ink = try m.add([.init("red", .color, [.color([1, 0, 0, 1])]), .init("blue", .color, [.color([0, 0, 1, 1])]), .init("glass", .color, [.color([0, 1, 0, 0.5])])], to: base).1
  let v = try m.add([.init("space", .number, [.number(10), .number(20)]), .init("round", .number, [.number(4), .number(12)]), .init("back", .color, [.link(ink[0]), .link(ink[1])]), .init("word", .text, [.text("Day"), .text("Night")]), .init("shows", .bool, [.bool(true), .bool(false)]), .init("half", .number, [.number(50), .number(25)]), .init("other", .number, [.number(7), .number(9)]), .init("veil", .color, [.link(ink[2]), .link(ink[1])])], to: set).1
  let (space, round, back, word, shows, half, other, veil) = (v[0], v[1], v[2], v[3], v[4], v[5], v[6], v[7])

  // Small in Card in Outer
  let small = try k.make("FRAME", "Small", (0, 0, 60, 40)); _ = try k.words("In", "Word", in: small); _ = try k.make("ROUNDED_RECTANGLE", "Dot", (40, 8, 10, 10), in: small); _ = try s.change([(small, [.flow(.direction(1)), .fill([0.9, 0.9, 0.9])])]); _ = try s.change([(small, [.flow(.gap(4)), .flow(.pads([4, 4, 4, 4])), .strokeWeight(1)])])
  let smallMain = try s.makeComponent([small]).1
  let card = try k.make("FRAME", "Card", (0, 100, 200, 120)); let box = try k.make("ROUNDED_RECTANGLE", "Box", (10, 10, 40, 40), in: card), label = try k.words("Label", "Label", in: card), row = try k.make("FRAME", "Row", (10, 60, 100, 30), in: card); _ = try k.make("ROUNDED_RECTANGLE", "R1", (0, 0, 20, 20), in: row); _ = try k.make("ELLIPSE", "R2", (30, 0, 20, 20), in: row); _ = try k.make("LINE", "Line", (0, 0, 50, 0), in: row)
  _ = try s.change([(row, [.flow(.direction(1))]), (box, [.fill([0, 0.5, 0.5]), .radius(3)])]); let nest = try s.placeCopy(of: smallMain.index, in: card, at: CGPoint(x: 150, y: 60)).1
  _ = try s.change([(card, [.flow(.direction(2)), .fill([1, 1, 1])])]); _ = try s.change([(card, [.flow(.gap(8)), .flow(.pads([12, 12, 12, 12])), .radius(8), .paint(.strokes, .add), .strokeWeight(2), .effect(.add(1)), .opacity(0.9), .look(.smoothing(0.6)), .look(.dash([6, 6])), .flow(.limits(1, least: 20, most: 800))])]); _ = try s.recorded { try s.setClip(card, false) }
  let cardMain = try s.makeComponent([card]).1; _ = (label, nest)
  let outer = try k.make("FRAME", "Outer", (0, 400, 300, 200)); _ = try s.placeCopy(of: cardMain.index, in: outer, at: CGPoint(x: 150, y: 80)); let outerMain = try s.makeComponent([outer]).1
  // Tied: the same card, with links, limits and a mode of its own
  let tied = try k.make("FRAME", "Tied", (0, 700, 200, 120)); let tbox = try k.make("ROUNDED_RECTANGLE", "Box", (10, 10, 40, 40), in: tied); let tlabel = try k.words("Label", "Label", in: tied); _ = try s.change([(tied, [.flow(.direction(2)), .fill([1, 1, 1]), .paint(.strokes, .add), .effect(.add(1))])]); _ = try s.change([(tied, [.flow(.limits(0, least: 50, most: 900))])])
  _ = try s.bind([tied], Bound.gap, to: space); _ = try s.bind([tied], [6, 7, 8, 9], to: space); _ = try s.bind([tied], Bound.radius, to: round); _ = try s.bind([tied], Bound.opacity, to: half); _ = try s.change([(tied, [.paint(.fills, .follow(0, back)), .paint(.strokes, .follow(0, back)), .effect(.follow(0, back))])])
  _ = try s.bind([tbox], Bound.radius, to: round); _ = try s.bind([tbox], Bound.width, to: space); _ = try s.bind([tbox], Bound.visible, to: shows); _ = try s.bind([tlabel], Bound.words, to: word); _ = try s.change([(tbox, [.paint(.fills, .follow(0, back))])])
  let tiedMain = try s.makeComponent([tied]).1; _ = try m.choose(dark, for: set, on: [tiedMain])

  // Where instances stand
  func copy(_ i: Int, _ name: String, _ x: CGFloat, _ y: CGFloat) throws -> Node { let n = try s.placeCopy(of: i, in: p, at: CGPoint(x: x, y: y)).1; _ = try s.change([(n, [.rename(name)])]); return n }
  var spots: [(String, Node, () -> Node)] = []
  let a = try copy(cardMain.index, "A", 600, 100), o = try copy(outerMain.index, "O", 1000, 100), big0 = try copy(cardMain.index, "Big", 600, 600), t = try copy(tiedMain.index, "T", 1000, 600), dim = try k.make("FRAME", "Dim", (1400, 0, 400, 400)), turned = try copy(cardMain.index, "Turned", 600, 1100), hid = try copy(cardMain.index, "Hidden", 1000, 1100), stuck = try copy(tiedMain.index, "Locked", 1400, 1100)
  _ = try m.choose(dark, for: set, on: [dim]); let night = try s.placeCopy(of: tiedMain.index, in: dim, at: CGPoint(x: 200, y: 200)).1; _ = try s.change([(night, [.rename("Night")])])
  let big = try s.scale([big0], by: 2, about: CGPoint(x: 600, y: 600)).1[0]; _ = try s.change([(turned, [.transform(CGAffineTransform(a: 0, b: 1, c: 1, d: 0, tx: 600, ty: 1100))])]); _ = try s.change([(hid, [.visible(false)])]); _ = try s.change([(stuck, [.look(.pinned(true))])])
  spots = [("an instance", a, { a }), ("one in an instance", o, { b.kid(o, "Card") }), ("one in one in an instance", o, { b.kid(o, "Card", "Small") }), ("a scaled one", big, { big }), ("one in a scaled one", big, { b.kid(big, "Small") }), ("a tied one", t, { t }), ("one in another mode", night, { night }), ("a turned one", turned, { turned }), ("a hidden one", hid, { hid }), ("a locked one", stuck, { stuck })]
  b.settle(); k.check("made here: written as in real files", b.known.isEmpty, "\n    " + b.known.map { "\($0.key): \($0.value.joined(separator: "; "))" }.sorted().prefix(12).joined(separator: "\n    ")); try b.again("made here", b.tell())

  // Changes to the instance itself
  func edit(_ e: Edit...) -> (Node) throws -> Step { { n in try s.change([(n, e)]) } }
  var acts: [(String, (Node) throws -> Step)] = [
    ("fill", edit(.fill([1, 0, 1]))), ("fill added", edit(.paint(.fills, .add))), ("fill removed", edit(.paint(.fills, .remove(0)))), ("fill hidden", edit(.paint(.fills, .visible(0, false)))), ("fill tied", edit(.paint(.fills, .follow(0, back)))), ("fill tied to a see-through one", edit(.paint(.fills, .follow(0, veil)))), ("fill let go", edit(.paint(.fills, .follow(0, nil)))),
    ("stroke", edit(.paint(.strokes, .color(0, [1, 0, 0])))), ("stroke removed", edit(.paint(.strokes, .remove(0)))), ("stroke weight", edit(.strokeWeight(5))), ("stroke weight 0", edit(.strokeWeight(0))), ("stroke of one side", edit(.look(.sides([6, nil, nil, nil])))), ("stroke outside", edit(.look(.side(2)))), ("dashes", edit(.look(.dash([3, 4])))), ("dashes gone", edit(.look(.dash([])))), ("clipped", { n in try s.recorded { try s.setClip(n, true) } }), ("not clipped", { n in try s.recorded { try s.setClip(n, false) } }), ("a mask", edit(.shape(.mask(true)))), ("no least height", edit(.flow(.limits(1, least: 0, most: nil)))), ("no most height", edit(.flow(.limits(1, least: nil, most: 0)))),
    ("corners", edit(.radius(15))), ("corners 0", edit(.radius(0))), ("one corner", edit(.look(.corners([9, nil, nil, nil])))), ("two corners", edit(.look(.corners([nil, nil, 11, 11])))), ("corner smoothing", edit(.look(.smoothing(1)))), ("corner smoothing off", edit(.look(.smoothing(0)))), ("opacity", edit(.opacity(0.4))), ("opacity 1", edit(.opacity(1))), ("opacity 0", edit(.opacity(0))), ("blend", edit(.look(.blend(3)))), ("hidden", edit(.visible(false))), ("renamed", edit(.rename("Mine"))),
    ("effect added", edit(.effect(.add(2)))), ("effect removed", edit(.effect(.remove(0)))), ("shadow larger", edit(.effect(.radius(0, 30)))), ("no effects", edit(.effect(.clear))),
    ("gap", edit(.flow(.gap(30)))), ("gap 0", edit(.flow(.gap(0)))), ("padding", edit(.flow(.pads([1, 2, 3, 4])))), ("one padding", edit(.flow(.pads([33, nil, nil, nil])))), ("alignment", edit(.flow(.align(main: 1, cross: 2)))), ("alignment at the start", edit(.flow(.align(main: 0, cross: 0)))), ("auto gap", edit(.flow(.auto(.between)))),
    ("larger", { n in try s.change([(n, [.resize(CGSize(width: 260, height: 200))])]) }), ("wide fixed", edit(.flow(.size(0, .fixed)))), ("high fixed", edit(.flow(.size(1, .fixed)))), ("wide hug", edit(.flow(.size(0, .hug)))), ("high hug", edit(.flow(.size(1, .hug)))), ("least width", edit(.flow(.limits(0, least: 220, most: nil)))), ("most width", edit(.flow(.limits(0, least: nil, most: 400)))), ("no least width", edit(.flow(.limits(0, least: 0, most: nil)))), ("no most width", edit(.flow(.limits(0, least: nil, most: 0)))),
    ("opacity tied", { try s.bind([$0], Bound.opacity, to: half) }), ("gap tied", { try s.bind([$0], Bound.gap, to: other) }), ("corners tied", { try s.bind([$0], Bound.radius, to: other) }), ("padding tied", { try s.bind([$0], [6], to: other) }), ("width tied", { try s.bind([$0], Bound.width, to: other) }), ("shown tied", { try s.bind([$0], Bound.visible, to: shows) }), ("stroke weight tied", { try s.bind([$0], Bound.strokeWidth, to: other) }), ("least width tied", { try s.bind([$0], [24], to: other) }),
    ("opacity let go", { try s.bind([$0], Bound.opacity, to: nil) }), ("gap let go", { try s.bind([$0], Bound.gap, to: nil) }), ("corners let go", { try s.bind([$0], Bound.radius, to: nil) }), ("padding let go", { try s.bind([$0], [6, 7, 8, 9], to: nil) }),
    ("mode light", { try m.choose(m.modes(of: set)[0].id, for: set, on: [$0]) }), ("mode dark", { try m.choose(dark, for: set, on: [$0]) }), ("mode auto", { try m.choose(nil, for: set, on: [$0]) }),
    ("another component", { try s.swap($0, to: smallMain.index) }), ("a tied component", { try s.swap($0, to: tiedMain.index) }), ("reset", { try s.reset($0, s.differences($0)) }), ("detached", { try s.detach([$0]).0 }), ("deleted", { try s.delete([$0]) }), ("duplicated", { try s.duplicate([$0], by: CGPoint(x: 20, y: 20)).0 }) ]
  // Changes to layers in it
  func inner(_ way: String..., f: @escaping (Node) throws -> Step) -> (Node) throws -> Step { { n in var q = n; for x in way { guard let c = q.children.first(where: { $0.p.name == x }) else { throw Refusal(message: "no such layer") }; q = c }; return try f(q) } }
  for (w, f) in acts where !["another component", "a tied component", "reset", "detached", "duplicated", "mode auto", "wide hug", "high hug"].contains(w) { acts.append(("box: " + w, inner("Box", f: f))) }
  for (w, f) in acts where ["fill", "gap", "padding", "alignment", "wide fixed", "larger", "gap tied", "opacity", "reset", "wide hug", "mode dark"].contains(w) { acts.append(("row: " + w, inner("Row", f: f))) }
  acts += [("words", inner("Label") { try k.say("Another one", $0) }), ("words tied", inner("Label") { try s.bind([$0], Bound.words, to: word) }), ("words let go", inner("Label") { try s.bind([$0], Bound.words, to: nil) }), ("letters larger", inner("Label") { n in try s.changeText(n) { var x = try $0.textModel(n); try $0.restyle(&x, nil, .size(30)); try $0.write(n, x) } }), ("size of letters tied", inner("Label") { try s.bind([$0], Bound.fontSize, to: space) }), ("label: reset", inner("Label") { try s.reset($0, s.differences($0)) }),
    ("line: thicker", inner("Row", "Line") { try s.change([($0, [.strokeWeight(4)])]) }), ("ellipse: fill", inner("Row", "R2") { try s.change([($0, [.fill([1, 0, 0])])]) }), ("in small: words", inner("Small", "Word") { try k.say("Other words", $0) }), ("in small: fill", inner("Small", "Dot") { try s.change([($0, [.fill([1, 0, 0])])]) })]
  func wanted(_ w: String) -> Bool { only.allSatisfy { w.contains($0) } }
  // All of it takes three minutes: without words, only some kinds of instances get every change, and the file is opened again after every fifth.
  let full = Set(["an instance", "one in an instance", "a tied one"]); var turn = 0
  func due(_ where_: String, _ w: String) -> Bool { only.isEmpty ? full.contains(where_) || !w.contains(": ") : true }; func opens() -> Bool { turn += 1; return !only.isEmpty || turn % 5 == 0 }
  for (where_, _, n) in spots { for (w, f) in acts { let name = "\(where_), \(w)"; guard due(where_, w), wanted(name) else { continue }; let q = n(), alone = q.p.type == "INSTANCE" && !q.insideInstance && !["detached", "deleted"].contains(w); try b.one(name, open: opens(), check: alone ? q : nil) { try f(q) } } }
  // The same on an instance that has many changes of its own already
  func dress(_ n: Node) throws { _ = try s.change([(n, [.fill([0.2, 0.4, 0.6]), .radius(20), .opacity(0.5), .flow(.gap(17)), .flow(.pads([9, 9, 9, 9])), .strokeWeight(3), .look(.dash([2, 2])), .effect(.radius(0, 12))])]); let c = b.kid(n, "Box"); _ = try s.change([(c, [.fill([0.3, 0.1, 0.9]), .radius(9), .opacity(0.7)])]); _ = try k.say("My own words", b.kid(n, "Label")) }
  for n in [a, t, big] { try dress(n) }; _ = try s.bind([a], Bound.opacity, to: half); _ = try s.bind([a], Bound.gap, to: other); _ = try m.choose(dark, for: set, on: [a]); let l = b.news(b.j); k.check("changed a lot: written as in real files", l.isEmpty, "\n    " + l.prefix(8).joined(separator: "\n    ")); b.settle()
  for (where_, n) in [("a changed one", a), ("a changed tied one", t), ("a changed scaled one", big)] { for (w, f) in acts { let name = "\(where_), \(w)"; guard due(where_, w), wanted(name) else { continue }; try b.one(name, open: opens()) { try f(n) } } }
  // Several at once, each with a look of its own: one step, and nothing gets mixed up
  let many = { [a, b.kid(o, "Card"), big, t, night] }
  for (w, e) in [("fill", [.fill([1, 0, 1])]), ("corners", [.radius(15)]), ("gap", [.flow(.gap(30))]), ("padding", [.flow(.pads([1, 2, 3, 4]))]), ("opacity", [.opacity(0.4)]), ("hidden", [.visible(false)]), ("effect", [.effect(.add(2))])] as [(String, [Edit])] { let name = "several, \(w)"; if wanted(name) { try b.one(name) { try s.change(many().map { ($0, e) }) } } }
  for (w, f) in [("opacity tied", { try s.bind(many(), Bound.opacity, to: half) }), ("gap let go", { try s.bind(many(), Bound.gap, to: nil) }), ("mode dark", { try m.choose(dark, for: set, on: many()) }), ("mode auto", { try m.choose(nil, for: set, on: many()) }), ("another component", { try s.swap(many(), to: smallMain.index) }), ("detached", { try s.detach(many()).0 }), ("deleted", { try s.delete([a, big, t, night]) }), ("duplicated", { try s.duplicate([a, big, t, night], by: CGPoint(x: 9, y: 9)).0 }), ("copied and pasted", { try s.paste(s.copied([a, big, t, night]), into: p, above: nil) { $0 }.0 })] as [(String, () throws -> Step)] { let name = "several, \(w)"; if wanted(name) { try b.one(name, f) } }
  if !only.isEmpty { print((b.refused.map { "  refused " + $0 } + b.nothing.map { "  changed nothing: " + $0 }).joined(separator: "\n")) }; return k.end()
}

/// figtool file partsreal : a real file, untouched. Whether instances are written and read as this program expects. Counts and names of fields only.
func partsReal(_ from: URL) throws {
  let g = try Engine(from), s = g.scene, j = PartsCheck(s); defer { withExtendedLifetime(g) { g.stop() } }; var wrote: [String: Int] = [:], read: [String: Int] = [:], n = 0, first: [String: Int] = [:]
  for (_, l) in j.faults() { for x in l { wrote[String(x.prefix { $0 != ":" }), default: 0] += 1 } }
  for i in 0..<s.total() where s.kind(i) == "INSTANCE" { autoreleasepool { _ = j.reads(i) } }     // modes are met while layers are read
  for i in 0..<s.total() where s.kind(i) == "INSTANCE" { autoreleasepool { n += 1; for x in j.reads(i) { read[x, default: 0] += 1; if first[x] == nil { first[x] = i } } } }
  print("instances", n, "| written otherwise:", wrote.sorted { $0.value > $1.value }.map { "\($0.key) \($0.value)" }.joined(separator: ", "), "| read otherwise:", read.sorted { $0.value > $1.value }.map { "\($0.key) \($0.value) (#\(first[$0.key]!))" }.joined(separator: ", "), "| sets:", j.sets().count) }

/// figtool file partsbig [seed] : the same changes on instances of a real file, taken by chance, every one looked at with undo. The file isn't written to. Counts, names of changes and of fields only.
func partsBig(_ from: URL, _ seed: Int) throws -> Bool {
  setvbuf(stdout, nil, _IOLBF, 0); let g = try Engine(from), s = g.scene, j = PartsCheck(s), m = s.modes; defer { withExtendedLifetime(g) { g.stop() } }; var n = UInt64(truncatingIfNeeded: seed) &* 2862933555777941757 &+ 3037000493; func chance(_ k: Int) -> Int { n = n &* 6364136223846793005 &+ 1442695040888963407; return Int(n >> 33) % max(k, 1) }
  let many = s.pages.map { p in s.everything(in: p).filter { s.kind($0) == "INSTANCE" }.count }, home = many.indices.max { many[$0] < many[$1] }!, page = try s.page(home); s.shown = page; var all: [Node] = [], todo = page.children; while let k = todo.popLast(), all.count < 40_000 { if k.p.type == "INSTANCE" { all.append(k) }; if k.hasChildren { todo += k.children } }
  let known = j.faults(), sets = m.groups(items: true).filter { $0.modes.count > 1 }, number = m.groups(items: true).flatMap(\.items).first { $0.kind == .number }?.id, parts = (0..<s.total()).filter { s.kind($0) == "SYMBOL" && !s.isGone($0) && s.climb($0) != nil }; var ok = 0, bad = 0, refused: [String: Int] = [:]
  func one(_ w: String, _ q: Node, _ f: (Node) throws -> Step) {
    let a = j.bytes(); let st: Step; do { st = try f(q) } catch let e as Refusal { refused[w + ": " + e.message.prefix(60), default: 0] += 1; if j.bytes() != a { bad += 1; print("FAIL", w, "refused, but something changed", q.index) }; return } catch { refused["\(w): \(error)", default: 0] += 1; return }
    let l = j.faults(changed: true).filter { known[$0.key] != $0.value }; if !l.isEmpty { bad += 1; print("FAIL", w, "#\(q.index)", l.prefix(2).map { "\($0.key): \($0.value.map { $0.prefix { $0 != ":" } }.joined(separator: ", "))" }) } else { ok += 1 }
    _ = s.revert(st, g.archive); let c = j.bytes(); if a == c { ok += 1 } else { bad += 1; print("FAIL", w, "undo", j.apart(a, c)) } }
  let acts: [(String, (Node) throws -> Step)] = [("fill", { try s.change([($0, [.fill([1, 0, 1])])]) }), ("corners", { try s.change([($0, [.radius(15)])]) }), ("gap", { try s.change([($0, [.flow(.gap(30))])]) }), ("padding", { try s.change([($0, [.flow(.pads([1, 2, 3, 4]))])]) }), ("opacity", { try s.change([($0, [.opacity(0.4)])]) }), ("hidden", { try s.change([($0, [.visible(false)])]) }), ("no fill", { try s.change([($0, [.paint(.fills, .remove(0))])]) }), ("stroke weight", { try s.change([($0, [.strokeWeight(5)])]) }), ("renamed", { try s.rename([($0, "Another name")]) }), ("larger", { q in try s.change([(q, [.resize(CGSize(width: (q.p.size?.width ?? 0) + 40, height: q.p.size?.height ?? 0))])]) }),
    ("reset", { try s.reset($0, s.differences($0)) }), ("detached", { try s.detach([$0]).0 }), ("exchanged", { try s.swap($0, to: parts[chance(parts.count)]) }), ("another variant", { q in guard let a = s.variantAxes(q).first(where: { $0.values.count > 1 }), let v = a.values.first(where: { $0 != a.now }), let to = s.variant(q, a.name, v) else { throw Refusal(message: "no variants") }; return try s.swap(q, to: to) }), ("tied", { try s.bind([$0], Bound.opacity, to: number ?? 0) }), ("let go", { q in let l = s.bindings(q).keys.filter { $0 != 12 && $0 != 13 }.sorted(); guard !l.isEmpty else { throw Refusal(message: "nothing to let go of") }; return try s.bind([q], [l[0]], to: nil) }),
    ("another mode", { q in guard let x = sets.first else { throw Refusal(message: "no modes") }; return try m.choose(x.modes[1].id, for: x.id, on: [q]) }), ("auto", { q in guard let k = m.own(q).keys.first else { throw Refusal(message: "no mode") }; return try m.choose(nil, for: k, on: [q]) }), ("a property", { q in guard let x = s.properties(q).first(where: { $0.kind == .bool }), case .bool(let v)? = x.value else { throw Refusal(message: "no yes or no") }; return try s.setProperty(q, x.id, .bool(!v)) })]
  print("instances", all.count, "on the page"); for _ in 0..<12 where !all.isEmpty { let q = all[chance(all.count)]; for (w, f) in acts { autoreleasepool { one(w, q, f) } } }
  // The same for components: what they have instances follow
  let mains = parts.filter { i in s.climb(i)?.page == home }; for _ in 0..<5 where !mains.isEmpty { let i = mains[chance(mains.count)]; var top: Node? = page; for k in s.climb(i)!.chain.reversed().dropFirst() { top = top?.children.first { $0.index == k } }; guard let q = top else { continue }
    for (w, f) in acts.prefix(10) where w != "larger" { autoreleasepool { let a = j.bytes(); do { let st = try f(q); _ = s.revert(st, g.archive); let c = j.bytes(); if a == c { ok += 1 } else { bad += 1; print("FAIL component,", w, "undo", j.apart(a, c)) } } catch { refused["component, \(w)", default: 0] += 1 } } } }
  // How long the most used component takes, and writing the file after it changed
  let used = s.componentUses(); if let i = parts.max(by: { s.copies(of: $0, used) < s.copies(of: $1, used) }) { var q: Node?; let top = s.climb(i).flatMap { c in try? s.page(c.page) }; q = top; for k in s.climb(i)?.chain.reversed().dropFirst() ?? [] { q = q?.children.first { $0.index == k } }
    let away = FileManager.default.temporaryDirectory.appendingPathComponent("partsbig-\(getpid()).fig"); defer { try? FileManager.default.removeItem(at: away) }
    func timed(_ w: String, _ f: () throws -> Void) { let t = Date(); do { try f() } catch { print("    ", w, error); return }; print("    ", w, String(format: "%.0f ms", Date().timeIntervalSince(t) * 1000)) }
    if let q { print("a component with \(s.copies(of: i, used)) instances:"); timed("writing the file") { try s.export(from: g.archive, to: away) }; var st: Step?
      timed("another name") { st = try s.change([(q, [.rename("Another")])]) }; if let x = st { timed("undo") { _ = s.revert(x, g.archive) } }; timed("another fill") { st = try s.change([(q, [.fill([1, 0, 1])])]) }; timed("writing the file after that") { try s.export(from: g.archive, to: away) }; if let x = st { timed("undo") { _ = s.revert(x, g.archive) } } }; withExtendedLifetime(top) {} }
  print("refused:", refused.sorted { $0.value > $1.value }.map { "\($0.value) \($0.key)" }.joined(separator: "; ")); print(bad == 0 ? "PASS" : "FAIL", ok, "ok,", bad, "bad"); return bad == 0 }
