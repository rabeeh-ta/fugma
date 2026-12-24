import Foundation
import CoreGraphics
import FigCodec

/// Finds, replaces, undoes, does it again and opens the result, for one kind of replacing.
private final class Round {
  let g: Engine, search: FileSearch, t: Arranging.Tally
  init(_ g: Engine, _ t: Arranging.Tally) { self.g = g; self.t = t; search = g.sync { FileSearch(g.scene) }; search.prepare() }
  func find(_ s: Swap, page: Int? = nil) -> (l: [Place], away: Int, ms: Double, first: Double) {
    let t0 = Date(); var l: [Place] = [], first = -1.0; let f = g.sync { () -> SwapFinder in search.refresh(); return SwapFinder(g.scene, search) }
    f.find(s, only: page, in: g, live: { true }) { l += $0; if first < 0 { first = Date().timeIntervalSince(t0) * 1000 } }
    return (l, f.away, Date().timeIntervalSince(t0) * 1000, first) }
  /// `loose`: designs of other people, where only numbers may be printed.
  func run(_ name: String, _ s: Swap, page: Int? = nil, reopen: Bool = true) throws {
    let a = find(s, page: page), shown = a.l.filter { !$0.quiet }, can = shown.filter { $0.reason == nil && !$0.linked }, no = shown.filter { $0.reason != nil }
    let clean = g.scene.doc.edits; var before: [[Int]: String] = [:]; if case .text = s { before = try g.sync { try g.scene.shownWords(every: every) } }
    let t0 = Date(); let (step, r) = try g.sync { try g.scene.swap(a.l, s) }; let took = Date().timeIntervalSince(t0) * 1000
    print(String(format: "%@: %d places (%d linked, %d refused, %d in copies), %d away, first after %.0f ms, all after %.0f ms | changed %d layers, %d matches, %d refused, %d kept their size, %d left loose, in %.0f ms", name, shown.count, shown.filter(\.linked).count, no.count, shown.filter(\.inCopy).count, a.away, a.first, a.ms, r.layers, r.hits, r.refused.count, r.kept, r.loose, took))
    t.check("\(name): all that could be were changed", r.layers + r.refused.count == can.count + no.count)
    if case .text(let x, let y, let c, let w) = s { let m = Matcher(x, matchCase: c, wholeWord: w), now = try g.sync { try g.scene.shownWords(every: every) }
      let wrong = before.filter { k, v in guard let q = now[k] else { return true }; if q == v { return false }; let o = NSMutableString(string: v); for z in m.ranges(v).reversed() { o.replaceCharacters(in: z, with: y) }; return q != o as String }
      t.check("\(name): copies keep the words that were not about this", wrong.isEmpty); print("   words in copies: \(before.count) looked at, \(before.filter { now[$0.key] != $0.value }.count) changed, \(wrong.count) wrong") }
    let kinds = Dictionary(grouping: r.refused, by: { ($0.reason ?? "").components(separatedBy: " ").prefix(2).joined(separator: " ") }).mapValues(\.count); if !kinds.isEmpty { print("   stay:", kinds.map { "\($0.key)… \($0.value)" }.sorted().joined(separator: ", ")) }
    let b = find(s, page: page).l.filter { !$0.quiet && !$0.linked }; if case .text(let x, let y, _, _) = s, y.localizedCaseInsensitiveContains(x) {} else { t.check("\(name): only refused ones are left", Set(b.map(\.trail)) == Set(r.refused.map(\.trail))); if b.count != r.refused.count { print("   left", b.count, "refused", r.refused.count) } }
    let d = try g.scene.differences(since: clean), hosts = Set(a.l.map(\.host)); let other = d.filter { !hosts.contains($0.key) }
    var allowed: Set<String> = ["size", "transform", "fillGeometry", "strokeGeometry", "derivedSymbolData", "derivedTextData", "componentPropDefs"]; if case .color = s { allowed = [] }
    t.check("\(name): layers around only moved or changed size", try other.allSatisfy { try $0.value.subtracting(["symbolData"]).isSubset(of: allowed) && (!$0.value.contains("symbolData") || g.scene.onlyResized($0.key, since: clean)) }); if !other.isEmpty { print("   around:", other.count, "fields", Set(other.values.flatMap { $0 }).sorted()) }
    if case .color = s { let ok: Set<String> = ["fillPaints", "strokePaints", "styleIdForFill", "styleIdForStrokeFill", "textData", "symbolData", "componentPropAssignments"]; t.check("\(name): nothing but paints changed", d.values.allSatisfy { $0.isSubset(of: ok) }) }
    let after = g.scene.doc.edits
    if reopen { let t1 = Date(), q = try g.scene.reopened(); t.check("\(name): untouched records are the same byte for byte", q.wrong.isEmpty); print(String(format: "   opened again in %.0f ms: %d records the same, %d changed, %d copies without old lines, %d wrong", Date().timeIntervalSince(t1) * 1000, q.same, q.changed, q.tidied, q.wrong.count)) }
    let t2 = Date(), back = g.sync { g.scene.revert(step, g.archive) }; t.check("\(name): one undo takes all of it back", g.scene.doc.edits.allSatisfy { clean[$0.key] == $0.value } && clean.allSatisfy { g.scene.doc.edits[$0.key] == $0.value }); let undo = Date().timeIntervalSince(t2) * 1000
    t.check("\(name): redo is the same", { _ = g.scene.revert(back, g.archive); return g.scene.doc.edits == after }()); print(String(format: "   undone in %.0f ms", undo)); redo = step }
  var every = 1
  var redo: Step?
  func clear(_ clean: [Int: Data]) { g.scene.doc.edits = clean; g.scene.trim() }
}

/// figtool folder replacetest : a small design with everything that replacing has to get right
func replaceTest(_ dir: URL) throws {
  let t = Arranging.Tally(), fm = FileManager.default; try fm.createDirectory(at: dir, withIntermediateDirectories: true)
  func ranges(_ s: String, _ q: String, _ c: Bool, _ w: Bool) -> [Int] { Matcher(q, matchCase: c, wholeWord: w).ranges(s).map(\.location) }
  t.check("either case", ranges("Cat cat CAT", "cat", false, false) == [0, 4, 8]); t.check("match case", ranges("Cat cat CAT", "cat", true, false) == [4]); t.check("whole word", ranges("cat concat cats cat", "cat", false, true) == [0, 16])
  t.check("whole word beside signs", ranges("(cat), cat's cat_x", "cat", false, true) == [1, 7]); t.check("signs", ranges("a+b a+b", "+", false, true) == [1, 5]); t.check("no half letters", ranges("cafe\u{301} cafe", "cafe", false, false) == [6]); t.check("emoji", ranges("👩‍👩‍👧 cat", "cat", false, true) == [9]); t.check("one after another", ranges("aaaa", "aa", false, false) == [0, 2])
  t.check("other alphabets", ranges("Größe ÖL", "öl", false, true) == [6]); t.check("nothing", ranges("", "a", false, false).isEmpty && ranges("a", "", false, false).isEmpty)

  let u = dir.appendingPathComponent("Replace.fig"), out = dir.appendingPathComponent("Replaced.fig"); try Blank.write(to: u); let g = try Engine(u), s = g.scene, p = try s.page(0)
  func words(_ x: String, _ n: Node, _ at: CGPoint, _ f: String = "Helvetica", _ style: String = "Regular") throws -> Node { var m = TextModel(); m.base.family = f; m.base.style = style; m.base.size = 16; m.autoSize = 1; m.replace(0..<0, with: x, style: 0); return try s.createText(m, in: n, at: at) }
  let main = try s.create("SYMBOL", name: "Button", in: p, frame: CGRect(x: 0, y: 0, width: 300, height: 60)); _ = try words("Buy now", main, CGPoint(x: 10, y: 10)); _ = try s.change([(main, [.fill([1, 0, 0])])])
  let copies = try [100, 200, 300].map { y in try s.duplicate([main], by: CGPoint(x: 0, y: y)).1[0] }
  func text(_ c: Node) -> Node { c.children.first { $0.p.type == "TEXT" }! }
  func set(_ n: Node, _ x: String) throws { _ = try s.changeText(n) { s in var m = try s.textModel(n); m.replace(0..<m.chars.count, with: x, style: m.ids.first ?? 0); try s.write(n, m) } }
  try set(text(copies[1]), "Buy later"); _ = try s.change([(copies[2], [.fill([0, 0, 1])])])
  let frame = try s.create("FRAME", name: "Screen", in: p, frame: CGRect(x: 500, y: 0, width: 400, height: 800)); let mixed = try words("Please buy, buyer: BUY", frame, CGPoint(x: 10, y: 10)); _ = try words("No match", frame, CGPoint(x: 10, y: 200), "Courier")
  _ = try s.changeText(mixed) { s in var m = try s.textModel(mixed); try s.restyle(&m, 7..<10, .color([1, 0, 0, 1])); try s.restyle(&m, 19..<22, .font("Courier", nil)); try s.write(mixed, m) }
  let lost = try words("Buy lost", frame, CGPoint(x: 10, y: 300)); _ = lost; _ = try s.addPage("Second", at: 1); let p2 = try s.page(1); _ = try words("buy here", p2, .zero)
  try s.export(from: g.archive, to: u); g.stop()

  let e = try Engine(u), r = Round(e, t); func say(_ i: Int) throws -> String { try e.scene.textModel(i).text }
  let buy = Swap.text("buy", with: "Sell", matchCase: false, wholeWord: false), l = r.find(buy).l
  t.check("places: the component, one copy with its own words, three texts", l.count == 5 && l.filter(\.inCopy).count == 1); t.check("a copy that repeats its component is not one", !l.contains { $0.host == copies[0].index && $0.inCopy }); t.check("counts", l.map(\.hits).sorted() == [1, 1, 1, 1, 3])
  t.check("one page", r.find(buy, page: 1).l.count == 1 && r.find(buy, page: 0).l.count == 4); t.check("whole word", r.find(.text("buy", with: "x", matchCase: false, wholeWord: true)).l.first { $0.text.hasPrefix("Please") }?.hits == 2); t.check("match case", r.find(.text("buy", with: "x", matchCase: true, wholeWord: false)).l.reduce(0) { $0 + $1.hits } == 3)
  try r.run("text", buy)
  func shown(_ e: Engine) throws -> [String] { try e.scene.page(0).children.flatMap { n in n.children.filter { $0.p.type == "TEXT" }.map { $0.p.text ?? "" } } }
  t.check("words after", try shown(e).sorted() == ["No match", "Please Sell, Seller: Sell", "Sell later", "Sell lost", "Sell now", "Sell now", "Sell now"]); t.check("the copies got nothing of their own", try e.scene.changesOwn(copies[0].index) == 0)
  let m = try e.scene.textModel(mixed.index); t.check("each stretch kept its look", m.color(m.style(at: 8)).prefix(3).elementsEqual([1, 0, 0]) && m.style(at: 22).family == "Courier" && m.style(at: 0).family == "Helvetica")
  try e.scene.export(from: e.archive, to: out); do { let z = try Engine(out); t.check("saved and opened again", try shown(z) == shown(e)); z.stop() }
  let one = r.find(.text("Sell", with: "", matchCase: true, wholeWord: false)).l.first { $0.inCopy }!; let (_, q) = try e.scene.swap([one], .text("Sell ", with: "", matchCase: true, wholeWord: false)); t.check("one place, taken out", try q.layers == 1 && shown(e).filter { $0 == "later" }.count == 1)
  let all = r.find(.text("later", with: "", matchCase: false, wholeWord: false)).l; let (back, w) = try e.scene.swap(all, .text("later", with: "", matchCase: false, wholeWord: false)); t.check("a text can become empty", w.layers == 1 && w.refused.isEmpty); _ = e.scene.revert(back)

  try r.run("colour", .color([1, 0, 0], with: [0, 0.5, 0], linked: false)); let n = try e.scene.page(0)
  func fill(_ i: Int) -> [CGFloat] { (n.children.first { $0.index == i }?.p.fills?.first?.color ?? []).map { ($0 * 100).rounded() / 100 } }
  t.check("component and its copies follow", fill(main.index) == [0, 0.5, 0, 1] && fill(copies[0].index) == [0, 0.5, 0, 1]); t.check("a copy with its own colour stays", fill(copies[2].index) == [0, 0, 1, 1]); t.check("a stretch of text", try e.scene.textModel(mixed.index).color(e.scene.textModel(mixed.index).style(at: 8)).prefix(3).elementsEqual([0, 0.5, 0]))
  try r.run("colour of one copy", .color([0, 0, 1], with: [1, 1, 0], linked: false)); do { let n = try e.scene.page(0); t.check("only that copy", (n.children.first { $0.index == copies[2].index }?.p.fills?.first?.color.prefix(3)).map { Array($0) == [1, 1, 0] } == true) }

  try r.run("font", .font("Helvetica", with: "Courier", linked: false)); func fonts(_ c: Int) throws -> [String] { let n = try e.scene.page(0).children.first { $0.index == c }!; return try e.scene.textModel(n.children.first { $0.p.type == "TEXT" }!).used.map(\.family).reduce(into: []) { if !$0.contains($1) { $0.append($1) } } }
  t.check("fonts after", try [main.index, copies[0].index, copies[1].index, frame.index].allSatisfy { try fonts($0) == ["Courier"] }); t.check("families", r.search.ready && e.sync { SwapFinder(e.scene, r.search) }.families(only: nil).map(\.name) == ["Courier"])
  try r.run("a font that isn't here", .font("Courier", with: "No Such Font", linked: false)); t.check("then nothing changes", try fonts(main.index) == ["Courier"])
  do { let k = r.find(.text("Sell", with: "x", matchCase: false, wholeWord: false)).l, was = e.scene.doc.edits; t.check("stopping takes everything back", { do { _ = try e.scene.swap(k, .text("Sell", with: "x", matchCase: false, wholeWord: false)) { $0 < 3 }; return false } catch { return e.scene.doc.edits == was } }())
    let q = Swap.text("l", with: "x", matchCase: false, wholeWord: false), k2 = r.find(q).l; var asked = 0
    t.check("stopping while copies are arranged does too", k2.contains(where: \.inCopy) && { do { _ = try e.scene.swap(k2, q) { n in asked += 1; return asked <= k2.count }; return false } catch { return e.scene.doc.edits == was && asked == k2.count + 1 } }()) }
  // A component's text that copies fill through a property: the link has to stay, or the copies lose their own words.
  let u2 = dir.appendingPathComponent("Property.fig"); try Blank.write(to: u2); let tag: Int, own: [Int]
  do { let g = try Engine(u2), s = g.scene, p = try s.page(0), main = try s.create("SYMBOL", name: "Tag", in: p, frame: CGRect(x: 0, y: 0, width: 300, height: 60)); var m = TextModel(); m.base.family = "Helvetica"; m.base.style = "Regular"; m.base.size = 16; m.autoSize = 1; m.replace(0..<0, with: "Buy tag", style: 0)
    let label = try s.createText(m, in: main, at: CGPoint(x: 10, y: 10)), c = try [100, 200].map { y in try s.duplicate([main], by: CGPoint(x: 0, y: y)).1[0] }; _ = try s.addTextProperty(label, of: main, own: "Keep me", in: c[0]); tag = main.index; own = c.map(\.index); try s.export(from: g.archive, to: u2); g.stop() }
  do { let e = try Engine(u2), r = Round(e, t); func words(_ i: Int) throws -> String? { try e.scene.layer(i).children.first { $0.p.type == "TEXT" }?.p.text }
    t.check("property: the copy shows its own words", try words(own[0]) == "Keep me" && words(own[1]) == "Buy tag")
    try r.run("property", buy); t.check("property: the copy still does", try words(own[0]) == "Keep me" && words(own[1]) == "Sell tag" && words(tag) == "Sell tag"); t.check("property: its first words follow", try e.scene.defaultWords(tag) == "Sell tag")
    try r.run("property of one copy", .text("Keep", with: "Hold", matchCase: true, wholeWord: false)); t.check("property: only that copy", try words(own[0]) == "Hold me" && words(own[1]) == "Sell tag"); e.stop() }
  try repeated(dir, t, many: false); try repeated(dir, t, many: true)
  e.stop(); for f in [u, out, u2] { try? fm.removeItem(at: f) }; print(t.ok, "passed,", t.bad, "failed"); if t.bad > 0 { exit(1) }
}

/// Replaces, takes it back, looks again and replaces again. Every time has to give the same as the first, and must leave no layers behind.
private func threeTimes(_ r: Round, _ name: String, _ s: Swap, page: Int? = nil, rounds: Int = 3) throws {
  let g = r.g, clean = g.scene.doc.edits, start = g.sync { g.scene.made }; var first: (edits: [Int: Data], print: String, layers: Int, refused: Int, loose: Int)?, ok = (found: true, same: true, back: true, redo: true), most = 0, trails: [[Int]]?, left: [Int] = []
  for _ in 0..<rounds { try autoreleasepool {
    let l = r.find(s, page: page).l; if let trails { ok.found = ok.found && trails == l.map(\.trail) } else { trails = l.map(\.trail) }
    let (step, x) = try g.sync { try g.scene.swap(l, s) { _ in most = max(most, g.scene.made); return true } }, edits = g.scene.doc.edits, print = g.scene.fingerprint()
    if let f = first { ok.same = ok.same && f.edits == edits && f.print == print && (f.layers, f.refused, f.loose) == (x.layers, x.refused.count, x.loose) } else { first = (edits, print, x.layers, x.refused.count, x.loose) }
    let back = g.sync { g.scene.revert(step, g.archive) }; ok.back = ok.back && g.scene.doc.edits == clean
    let redo = g.sync { g.scene.revert(back, g.archive) }; ok.redo = ok.redo && g.scene.doc.edits == edits && g.scene.fingerprint() == print
    _ = g.sync { g.scene.revert(redo, g.archive) }; ok.back = ok.back && g.scene.doc.edits == clean }
    left.append(g.sync { g.scene.made }) }
  r.t.check("\(name), again: something was changed", first!.layers > 0); r.t.check("\(name), again: the same places are found", ok.found); r.t.check("\(name), again: the same records every time", ok.same)
  r.t.check("\(name), again: undone every time", ok.back); r.t.check("\(name), again: done again every time", ok.redo); r.t.check("\(name), again: no layers stay behind", left.allSatisfy { $0 <= start + 1000 })
  print("   \(name), \(rounds) times: \(first!.layers) changed, \(first!.refused) refused, layers in memory \(start) before, \(most) at most, \(left.map(String.init).joined(separator: ", ")) after each") }

/// A component, copies with words of their own, and copies in copies. `many`: with so many layers that they can't all be in memory three times.
private func repeated(_ dir: URL, _ t: Arranging.Tally, many: Bool) throws {
  let u = dir.appendingPathComponent("Again.fig"); try Blank.write(to: u); defer { try? FileManager.default.removeItem(at: u) }
  do { let g = try Engine(u), s = g.scene, p = try s.page(0); defer { g.stop() }
    func words(_ x: String, _ n: Node, _ at: CGPoint) throws { var m = TextModel(); m.base.family = "Helvetica"; m.base.style = "Regular"; m.base.size = 16; m.autoSize = 1; m.replace(0..<0, with: x, style: 0); _ = try s.createText(m, in: n, at: at) }
    func say(_ c: Node, _ x: String) throws { let n = c.children.first { $0.p.type == "TEXT" }!; _ = try s.changeText(n) { s in var m = try s.textModel(n); m.replace(0..<m.chars.count, with: x, style: m.ids.first ?? 0); try s.write(n, m) } }
    let main = try s.create("SYMBOL", name: "Button", in: p, frame: CGRect(x: 0, y: 0, width: 300, height: 60)); try words("Buy now", main, CGPoint(x: 10, y: 10))
    if many { for k in 0..<400 { _ = try s.create("ROUNDED_RECTANGLE", name: "Dot", in: main, frame: CGRect(x: k % 100 * 3, y: 40 + k / 100 * 3, width: 2, height: 2)) } }
    let card = try s.create("SYMBOL", name: "Card", in: p, frame: CGRect(x: 0, y: 100, width: 400, height: 200)); try words("Buy a card", card, CGPoint(x: 10, y: 150)); let inner = try s.placeCopy(of: main.index, in: card, at: CGPoint(x: 20, y: 120)).1; try say(inner, "Buy inside")
    for k in 0..<(many ? 400 : 3) { let c = try s.placeCopy(of: main.index, in: p, at: CGPoint(x: 600, y: 100 * k)).1; if k > 0 { try say(c, "Buy number \(k)") } }
    for k in 0..<3 { let c = try s.placeCopy(of: card.index, in: p, at: CGPoint(x: 1200, y: 300 * k)).1; if k > 0 { try say(c, "Buy card \(k)") }; if k > 1 { try say(c.children.first { $0.p.type == "INSTANCE" }!, "Buy deep") } }
    try s.export(from: g.archive, to: u) }
  let e = try Engine(u), r = Round(e, t), kind = many ? "many layers" : "copies in copies"; defer { e.stop() }
  // With this, the window has most of the layers there may be.
  let window = try (0..<(many ? 2 : 1)).map { _ in try e.scene.page(0) }; if many { for p in window { var todo = [p]; while let n = todo.popLast() { todo += n.children } }; e.scene.shown = window[0] }; defer { withExtendedLifetime(window) {} }
  try threeTimes(r, "\(kind): words", .text("Buy", with: "Sell", matchCase: true, wholeWord: false)); try threeTimes(r, "\(kind): fonts", .font("Helvetica", with: "Courier", linked: false))
}

/// figtool file replacememory [text|colour|font|again [words] [all] [whole]] [noreopen] : the same on a real design, only in memory. Prints numbers, never words from the file.
func replaceMemory(_ u: URL, _ args: [String]) throws {
  setvbuf(stdout, nil, _IOLBF, 0); let t = Arranging.Tally(), e = try Engine(u), t0 = Date(), r = Round(e, t), clean = e.scene.doc.edits, again = !args.contains("noreopen"); print(String(format: "read for search in %.0f ms, %d records", Date().timeIntervalSince(t0) * 1000, e.scene.heads.count))
  r.every = max(1, e.scene.heads.count / 100_000)
  func wants(_ s: String) -> Bool { args.allSatisfy { $0 == "noreopen" } || args.contains(s) }
  if wants("text") {
    let many = Swap.text("e", with: "e", matchCase: true, wholeWord: false), a = r.find(many); print(String(format: "the letter e: %d places, first after %.0f ms, all after %.0f ms", a.l.count, a.first, a.ms))
    let all = ["the", "and", "name", "add", "user", "to", "in", "new", "all", "view"].map { ($0, r.find(.text($0, with: "x", matchCase: false, wholeWord: true)).l.count) }, w = all.min { abs($0.1 - 800) < abs($1.1 - 800) }!
    try r.run("a common word", .text(w.0, with: "Replaced words", matchCase: false, wholeWord: true), reopen: again); r.clear(clean) }
  if wants("colour") { for (n, c) in [("black", [0, 0, 0] as [CGFloat]), ("white", [1, 1, 1])] { try r.run(n, .color(c, with: [0.2, 0.4, 0.6], linked: false), reopen: again && n == "black"); r.clear(clean) } }
  if wants("linked") { try r.run("white with links", .color([1, 1, 1], with: [0.2, 0.4, 0.6], linked: true), reopen: again); r.clear(clean) }
  if wants("font") { let t1 = Date(), l = e.sync { SwapFinder(e.scene, r.search) }.families(only: nil); print(String(format: "%d families in %.0f ms", l.count, Date().timeIntervalSince(t1) * 1000))
    for (k, f) in l.prefix(3).enumerated() where f.name != "Helvetica" { try r.run("family \(k + 1)", .font(f.name, with: "Helvetica", linked: k == 0), reopen: again && k == 0); r.clear(clean) } }
  // The page with the most text, or every page: `figtool file replacememory again [words] [all] [whole]`.
  if args.contains("again") { let l = e.sync { SwapFinder(e.scene, r.search) }.families(only: nil), f = Swap.font(l.first { $0.name != "Helvetica" }!.name, with: "Helvetica", linked: true), page = Dictionary(grouping: r.find(f).l.filter { !$0.quiet }, by: \.page).max { ($0.value.count, $1.key) < ($1.value.count, $0.key) }!.key
    // Drawn once as the window does, or with `whole` read down to the last layer.
    let p = try e.scene.page(page); e.scene.shown = p; if args.contains("whole") { var todo = [p]; while let n = todo.popLast() { todo += n.children } } else { let b = Painter.bounds(p); _ = Painter(e.scene, e.archive).render(p, b, scale: 1600 / max(b.width, b.height)) }
    if args.contains("words") { try threeTimes(r, "words", .text("e", with: "a", matchCase: true, wholeWord: false), page: args.contains("all") ? nil : page) } else { try threeTimes(r, "font", f, page: args.contains("all") ? nil : page) } }
  e.stop(); print("ok", t.ok, "failed", t.bad); if t.bad > 0 { exit(1) }
}
