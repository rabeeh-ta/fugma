import Foundation
import CoreGraphics
import FigCodec

/// figtool folder twintest : the same file in two tabs. Each has its own layers; after a change in one, the other has to look like a page that was read anew.
func twinTest(_ dir: URL) throws -> Bool {
  try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true); let file = dir.appendingPathComponent("twins.fig"); try Blank.write(to: file)
  let g = try Engine(file); defer { g.stop() }; let s = g.scene; var good = 0, bad = 0
  func check(_ w: String, _ q: Bool, _ more: @autoclosure () -> String = "") { if q { good += 1 } else { bad += 1; print("FAILED \(w) \(more())") } }
  let one = try s.page(0), two = try s.page(0); s.shown = one; check("two views, two pages", one !== two && one.index == two.index)
  func look(_ n: Node, _ d: Int = 0) -> [String] {
    let p = n.p, t = p.transform ?? .identity; func f(_ v: CGFloat) -> String { String(format: "%.2f", v) }
    let me = "\(String(repeating: " ", count: d))\(n.index) \(p.name ?? "") \(p.type ?? "") \(f(t.a)) \(f(t.b)) \(f(t.tx)) \(f(t.ty)) \(p.size.map { "\(f($0.width))x\(f($0.height))" } ?? "") \(p.visible ?? true) \(f(p.opacity ?? 1)) \((p.fills ?? []).map { "\($0.type) \($0.color) \($0.opacity) \($0.visible)" }) \(p.radii ?? []) \(p.type == "TEXT" ? (try? s.textModel(n).text) ?? "" : "")"
    return [me] + n.children.flatMap { look($0, d + 1) } }
  /// `a` is where the change was made, `b` follows.
  func follow(_ w: String, _ st: Step, in b: Node) throws {
    let was = s.shown; s.shown = b; defer { s.shown = was }; let old = b.children; s.loosenSteps(on: b); let r = try s.renew(b, after: st)
    let now = look(b), new = look(try s.page(0)); check(w, now == new, "\n" + Swift.zip(now, new).filter { $0 != $1 }.prefix(3).map { "  has \($0)\n  is  \($1)" }.joined(separator: "\n") + " \(now.count) \(new.count)")
    let kept = b.children.filter { k in old.contains { $0 === k } }.count; check(w + ": what stayed the same isn't read again", kept >= b.children.count - max(r.new.count, 0), "\(kept) of \(b.children.count), \(r.new.count) new")
    check(w + ": parents", b.children.allSatisfy { $0.parent === b }) }
  /// A change in the first, seen in the second. Then undone from the second, which doesn't know its layers, and seen in the first; and done again.
  func turn(_ w: String, _ f: () throws -> Step) throws {
    s.shown = one; let before = look(one), st = try f(); check(w + ": something happened", !st.isEmpty); let after = look(one); try follow(w, st, in: two)
    check(w + ": the first still knows it", !s.isForeign(st, to: one)); let away = s.isForeign(st, to: two); check(w + ": foreign to the second", away || st.isLoose)
    s.shown = two; s.loosen(st); let back = s.revert(st, g.archive); let r = try s.renew(two, after: back); _ = r; check(w + ": undone in the second", look(two) == before, "\n" + Swift.zip(look(two), before).filter { $0 != $1 }.prefix(3).map { "  has \($0)\n  was \($1)" }.joined(separator: "\n")); try follow(w + ", undone", back, in: one); check(w + ": undone in the first", look(one) == before)
    s.shown = one; s.loosen(back); let again = s.revert(back, g.archive); _ = try s.renew(one, after: again); check(w + ": done again", look(one) == after); try follow(w + ", done again", again, in: two) }

  func box(_ name: String, _ r: CGRect, _ type: String = "ROUNDED_RECTANGLE", in p: Node? = nil) throws -> Step { try s.recorded { _ = try s.create(type, name: name, in: p ?? one, frame: r) } }
  func here(_ name: String) -> Node { func find(_ l: [Node]) -> Node? { for n in l { if n.p.name == name { return n }; if let k = find(n.children) { return k } }; return nil }; return find(one.children)! }
  try turn("a new layer") { try box("Box", CGRect(x: 0, y: 0, width: 100, height: 80)) }
  try turn("a new frame") { try box("Frame", CGRect(x: 200, y: 0, width: 300, height: 200), "FRAME") }
  try turn("a layer in it") { try box("Inside", CGRect(x: 220, y: 20, width: 50, height: 50), in: here("Frame")) }
  try turn("moved") { try s.change([(here("Box"), [.move(CGPoint(x: 40, y: 300))])]) }
  try turn("another size and look") { try s.change([(here("Inside"), [.resize(CGSize(width: 90, height: 40)), .opacity(0.5), .visible(false)])]) }
  try turn("a name") { try s.change([(here("Box"), [.rename("Card")])]) }
  try turn("into the frame") { try s.move([here("Card")], into: here("Frame"), at: 0) }
  try turn("out again") { try s.move([here("Card")], into: one, at: 0) }
  try turn("the order") { try s.move([here("Card")], into: one, at: 1) }
  try turn("a group") { try s.group([here("Card")], frame: false).0 }
  try turn("a text") { var m = TextModel(); m.replace(0..<0, with: "Hello", style: 0); return try s.recorded { _ = try s.createText(m, in: one, at: CGPoint(x: 0, y: 500)) } }
  // A component whose copy stands elsewhere on the page: it follows although nobody touched it
  try turn("a component") { try s.makeComponent([here("Frame")]).0 }
  try turn("a copy of it") { try s.placeCopy(of: here("Frame").index, in: one, at: CGPoint(x: 900, y: 100)).0 }
  let copy = one.children.first { $0.p.type == "INSTANCE" }!.index; func inside(_ p: Node) -> Node { p.children.first { $0.index == copy }!.children.first { $0.p.name == "Inside" }! }
  try turn("the component changes") { try s.change([(here("Frame").children.first { $0.p.name == "Inside" }!, [.visible(true), .resize(CGSize(width: 33, height: 44))])]) }
  check("the copy in the second view follows", inside(two).p.size == CGSize(width: 33, height: 44) && inside(two).p.visible != false, "\(String(describing: inside(two).p.size))")
  try turn("something in the copy") { try s.change([(inside(one), [.opacity(0.25)])]) }
  try turn("deleted") { try s.delete([here("Frame")]) }
  // A change made in the second view, with steps of the first still waiting to be undone
  s.shown = one; let mine = try s.change([(here("Card"), [.opacity(0.7)])]); try follow("mine", mine, in: two); s.shown = two
  let theirs = try s.change([(two.children.last!, [.opacity(0.3)])]); s.shown = one; try follow("theirs", theirs, in: one); check("a step that knew the layers before lets go of them", mine.isLoose); check("the other's own step stays", !s.isForeign(theirs, to: two))
  // Pages: the list changes, the layers don't
  let (page, k) = try s.addPage("Second", at: 1); check("a page has no layers to be foreign", !s.isForeign(page, to: two)); let r = s.reach(page); check("the list of pages is another", r.listed && !r.pages.contains(two.index)); _ = k
  // Reading two pages at once: what one no longer wants goes, the other's work stays
  let lock = NSLock(), done = DispatchSemaphore(value: 0); var ran: [String] = []; func job(_ w: String) -> () -> Void { { lock.lock(); ran.append(w); lock.unlock() } }
  g.access.lock(); let start = DispatchSemaphore(value: 0); for _ in 0..<12 { g.run(urgent: true) { start.wait() } }
  g.run(urgent: false, for: one, job("one")); g.run(urgent: false, for: two, job("two")); g.run(urgent: false, job("nobody's")); g.run(urgent: false, keep: true, job("kept")); g.dropBackground(sparing: [two]); g.access.unlock(); for _ in 0..<12 { start.signal() }
  g.run(urgent: false, keep: true) { done.signal() }; _ = done.wait(timeout: .now() + 5); Thread.sleep(forTimeInterval: 0.1); lock.lock(); check("only the page that was left", Set(ran) == ["two", "kept"], "\(ran)"); lock.unlock()
  // The file is what both views say
  let out = dir.appendingPathComponent("twins out.fig"); try? FileManager.default.removeItem(at: out); try s.export(from: g.archive, to: out); let h = try Engine(out); defer { h.stop() }
  func names(_ n: Node) -> [String] { [n.p.name ?? ""] + n.children.flatMap(names) }; check("saved", names(try h.scene.page(0)) == names(two) && names(two) == names(one)); try? FileManager.default.removeItem(at: out)
  print("two tabs: \(good) checks passed, \(bad) failed"); return bad == 0
}
