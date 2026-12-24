import Foundation
import CoreGraphics
import FigCodec

/// figtool folder nesttest : typing in a copy inside other copies. Every frame around the words that fits its contents has to grow and shrink with them.
func nestTest(_ dir: URL) throws -> Bool {
  var ok = 0, bad = 0; func check(_ w: String, _ b: Bool, _ more: @autoclosure () -> String = "") { if b { ok += 1 } else { bad += 1; print("FAIL", w, more()) } }
  let fm = FileManager.default; try fm.createDirectory(at: dir, withIntermediateDirectories: true); let u = dir.appendingPathComponent("nest.fig"), v = dir.appendingPathComponent("nest-out.fig"); defer { try? fm.removeItem(at: u); try? fm.removeItem(at: v) }
  try Blank.write(to: u); let g = try Engine(u), s = g.scene, p = try s.page(0); defer { g.stop() }; s.shown = p
  func look(_ n: Node) -> String { let z = n.p.size ?? .zero, t = n.p.transform ?? .identity; return String(format: "%@ %@ %.1f,%.1f %.1fx%.1f gap %.1f pads %@ align %d/%d\n", n.p.type ?? "", n.p.text ?? "", t.tx, t.ty, z.width, z.height, n.p.gap ?? 0, "\(n.pads)", n.p.flow?.alignMain ?? 0, n.p.flow?.alignCross ?? 0) + n.children.map(look).joined() }
  func chain(_ n: Node) -> [Node] { [n] + (n.children.first.map(chain) ?? []) }
  func text(_ n: Node) -> Node { chain(n).last! }
  func wide(_ n: Node) -> CGFloat { n.p.size?.width ?? -1 }
  func high(_ n: Node) -> CGFloat { n.p.size?.height ?? -1 }
  func type(_ t: Node, _ w: String) throws -> Step { try s.changeText(t) { s in var m = try s.textModel(t); m.replace(0..<m.chars.count, with: w, style: m.ids.first ?? 0); try s.write(t, m) } }
  func written(_ w: String, _ n: Node) throws { let a = look(n), b = look(try s.layer(n.index)); check(w + ": as written", a == b, a + "---\n" + b) }

  // As by hand: T "Send", Shift+A, component, Cmd+D; then Shift+A around the copy, component, Cmd+D; and so on.
  var m = TextModel(); m.base.size = 14; m.autoSize = 1; m.replace(0..<0, with: "Send", style: 0)
  var word: Node!; _ = try s.recorded { word = try s.createText(m, in: p, at: CGPoint(x: 100, y: 100)) }
  var inner = word!, ends: [(Int, String)] = [], mains: [Node] = [], y: CGFloat = 100
  for deep in 1...4 {
    let main = try s.makeComponent([try s.autoLayout([inner]).1]).1; mains.append(main); y += 200
    func copy(_ x: CGFloat) throws -> Node { try s.duplicate([main], by: CGPoint(x: x, y: y)).1[0] }
    let name = "\(deep) deep", c = try copy(0), all = chain(c), t = text(c), mainWas = look(main), was = look(c), widths = all.map(wide), before = wide(t); check(name + ": that many levels", all.count == deep + 1 && all.dropLast().allSatisfy { $0.sizing(0) == .hug && $0.sizing(1) == .hug }, look(c))
    let st = try type(t, "Send to everyone"), by = wide(t) - before; check(name + ": the text grew", by > 20); check(name + ": everything around it grew as much", Swift.zip(all, widths).allSatisfy { abs(wide($0) - $1 - by) < 0.02 }, look(c)); try written(name + ", longer", c); check(name + ": the component stays", look(main) == mainWas)
    let long = look(c), back = s.revert(st, g.archive); check(name + ": undone", look(c) == was); try written(name + ", undone", c); _ = s.revert(back, g.archive); check(name + ": done again", look(c) == long); try written(name + ", done again", c)
    _ = try type(t, "Go"); let less = wide(t) - before; check(name + ": shrinks", less < 0 && Swift.zip(all, widths).allSatisfy { abs(wide($0) - $1 - less) < 0.02 }, look(c)); try written(name + ", shorter", c)
    _ = try type(t, "Two\nlines"); check(name + ": grows down", high(c) - high(t) == CGFloat(20 * deep) && high(t) > 20, look(c)); try written(name + ", two lines", c); ends.append((c.index, look(c)))
    // The outer copy has a set width: only what is in it follows.
    let f = try copy(400), fw = wide(f), ft = text(f), fi = chain(f); _ = try s.change([(f, [.flow(.size(0, .fixed))])]); _ = try type(ft, "Send to everyone"); check(name + ", fixed: stays as wide", abs(wide(f) - fw) < 0.02, look(f)); if deep > 1 { check(name + ", fixed: the parts in it grew", fi.dropFirst().allSatisfy { wide($0) > 100 }, look(f)) }; try written(name + ", fixed", f); ends.append((f.index, look(f)))
    // It fills a frame of its own. Its height still follows the words, and so does that frame's.
    let l = try copy(800), (_, row) = try s.autoLayout([l]); _ = try s.change([(row, [.resize(CGSize(width: 300, height: high(row)))])]); _ = try s.change([(l, [.flow(.size(0, .fill))])]); let lt = text(l); check(name + ", filling: as wide as the room", abs(wide(l) - 280) < 0.02, look(row)); let tall = high(row), one = high(lt)
    _ = try type(lt, "Two\nlines"); check(name + ", filling: stays as wide and gets higher", abs(wide(l) - 280) < 0.02 && abs(high(row) - tall - (high(lt) - one)) < 0.02, look(row)); try written(name + ", filling", row); ends.append((row.index, look(row)))
    // A frame that fits the copy grows too.
    let h = try copy(1200), (_, around) = try s.autoLayout([h]), aw = wide(around), hw = wide(h); _ = try type(text(h), "Send to everyone"); check(name + ": a frame around the copy grows", wide(h) - hw > 20 && abs(wide(around) - aw - (wide(h) - hw)) < 0.02, look(around)); try written(name + ", in a frame", around); ends.append((around.index, look(around)))
    // Gap, padding and side of a copy, and of one inside it.
    for (k, i) in Set([0, deep - 1]).sorted().enumerated() { let c = try copy(1600 + 300 * CGFloat(k)), n = chain(c)[i], w = "\(name), level \(i + 1)", a = look(c), cw = wide(c), ch = high(c); check(w + ": spacing can change", s.canSpace(n))
      let x = try s.change([(n, [.flow(.pads([30, 4, 20, 6]))])]); check(w + ": padding shows", n.pads == [30, 4, 20, 6]); check(w + ": as large as that makes it", abs(wide(c) - cw - 30) < 0.02 && abs(high(c) - ch + 10) < 0.02, look(c)); try written(w + ", padding", c); check(w + ": the component stays", look(main) == mainWas)
      check(w + ": listed", s.differences(n).contains { $0.what == "Spacing" }, "\(s.differences(n).map { $0.what })"); let u = s.revert(x, g.archive); check(w + ": padding undone", look(c) == a); _ = s.revert(u, g.archive)
      _ = try type(text(c), "Send to everyone"); check(w + ": its own padding stays when the words change", n.pads == [30, 4, 20, 6]); try written(w + ", padding and words", c)
      _ = try s.change([(n, [.flow(.gap(17)), .flow(.align(main: 2, cross: 1))])]); try written(w + ", gap and side", c); _ = try s.change([(n, [.flow(.align(main: 0, cross: 0))])]); check(w + ": back at the start", (n.p.flow?.alignMain ?? 0) == 0); try written(w + ", back at the start", c)
      let d = s.differences(n).filter { $0.what == "Spacing" }; if d.count == 1 { _ = try s.reset(n, d); let q = chain(c)[i]; check(w + ": taken back", q.pads == [10, 10, 10, 10] && abs(wide(q) - wide(q.children[0]) - 20) < 0.02, look(c)); try written(w + ", taken back", c) }
      _ = try s.change([(chain(c)[i], [.flow(.pads([12, 12, 12, 12]))])]); ends.append((c.index, look(c)))
      do { _ = try s.change([(n, [.flow(.direction(2))])]); check(w + ": the direction stays the component's", false) } catch { check(w + ": the direction stays the component's", true) } }
    // The component changes: copies keep their own padding and take the rest.
    if deep == 2 { let c = try copy(2400); _ = try s.change([(c, [.flow(.pads([40, 40, 40, 40]))])]); let x = try s.change([(main, [.flow(.pads([5, 5, 5, 5]))])]); check("own padding stays when the component's changes", c.pads == [40, 40, 40, 40] && abs(wide(c) - wide(c.children[0]) - 80) < 0.02, look(c)); try written("own padding, component changed", c); _ = s.revert(x, g.archive); try written("own padding, component back", c) }
    inner = try copy(3000) }
  // Something drawn into a frame that arranges its layers takes its place there.
  do { var x: Node!, y: Node!; _ = try s.recorded { x = try s.create("ROUNDED_RECTANGLE", name: "One", in: p, frame: CGRect(x: 0, y: 9000, width: 40, height: 40)) }; let f = try s.autoLayout([x]).1, was = look(f)
    let st = try s.recorded { y = try s.create("ROUNDED_RECTANGLE", name: "Two", in: f, frame: CGRect(x: 5, y: 5, width: 30, height: 60)) }; check("drawn into a frame: in order", s.arranges(f) && high(f) + wide(f) > 60 + 30 + 40, look(f)); try written("drawn into a frame", f); check("drawn into a frame: apart", !x.pageFrame.intersects(y.pageFrame), look(f))
    let b = s.revert(st, g.archive); check("drawn into a frame: undone", look(f) == was); _ = s.revert(b, g.archive); _ = try s.recorded { _ = try s.createText(m, in: f, at: .zero) }; check("typed into a frame: in order", s.arranges(f) && f.children.count == 3, look(f)); try written("typed into a frame", f); ends.append((f.index, look(f))) }
  try s.export(from: g.archive, to: v); let e = try Engine(v); defer { e.stop() }
  for (i, l) in ends { guard let q = try e.scene.lookUp(s.id(try s.layer(i)))?.node else { check("still there", false); continue }; let now = look(q); check("the same after opening", now == look(try s.layer(i)) && now == l, now + "---\n" + l) }
  print(bad == 0 ? "PASS" : "FAIL", "checks passed:", ok, "failed:", bad); return bad == 0
}

/// figtool file nestbig : typing in real copies inside copies. Frames that were in order must be in order afterwards, by the file's own rules, and undoing brings every byte back. Only numbers are told.
func nestBig(_ from: URL) throws {
  let g = try Engine(from), s = g.scene, start = Date(); defer { g.stop() }; var tried = 0, right = 0, grew = 0, whole = 0, undone = 0, closed = 0, levels: [Int: Int] = [:], wrong: [String] = [], kinds: [String: Int] = [:], tiny = 0, far: CGFloat = 0, slow = 0.0
  func flat(_ n: Node) -> [Node] { [n] + n.children.flatMap(flat) }
  for k in s.pages.indices where Date().timeIntervalSince(start) < 85 { try autoreleasepool {
    let page = try s.page(k); s.shown = page; var here = 0, hosts: [Node] = []
    func find(_ n: Node) { guard hosts.count < 4000 else { return }; if n.p.type == "INSTANCE" { if n.arranges { hosts.append(n) }; return }; if n.p.visible != false { n.children.forEach(find) } }; page.children.forEach(find)
    for (j, h) in hosts.enumerated() where j % max(1, hosts.count / 120) == 0 && here < 60 && Date().timeIntervalSince(start) < 85 { try autoreleasepool {
      // A text at least two copies deep whose frames all fit their contents.
      let all = flat(h); guard all.count < 3000, let t = all.first(where: { n in guard n.p.type == "TEXT", n.p.flow?.autoSize == 1, n.p.visible != false, n.nearest !== h else { return false }; var q = n.parent; while let x = q { if !x.arranges || x.p.visible == false { return false }; if x === h { return true }; q = x.parent }; return false }) else { return }
      if s.closed(t) != nil || !((try? s.textModel(t).missingFonts.isEmpty) ?? false) { closed += 1; return }
      var path: [Node] = [], q = t.parent; while let x = q { path.append(x); if x.p.type == "CANVAS" || !x.arranges { path.removeLast(); break }; q = x.parent }
      let order = path.map { s.arranges($0) || $0.insideInstance && Solver.agrees($0) }, sizes = path.map { $0.p.size ?? .zero }, bytes = s.doc.edits, tw = t.p.size?.width ?? 0
      func say(_ n: Node) -> String { let z = n.p.size ?? .zero, t = n.p.transform ?? .identity; return String(format: "%.2fx%.2f at %.2f,%.2f, %d letters", z.width, z.height, t.tx, t.ty, n.p.text?.count ?? 0) }
      let was = flat(h).map(say); if flat(try s.layer(h.index)).map(say) != was { wrong.append("\(s.id(h)) differs before any change"); kinds["before any change", default: 0] += 1 }
      let at = Date(); guard let st = try? s.changeText(t, { s in var m = try s.textModel(t); m.replace(m.chars.count..<m.chars.count, with: " and some more words", style: m.ids.last ?? 0); try s.write(t, m) }) else { closed += 1; return }
      slow = max(slow, Date().timeIntervalSince(at) * 1000); tried += 1; here += 1; var deep = 1; for x in path where x.p.type == "INSTANCE" && x.insideInstance { deep += 1 }; levels[deep, default: 0] += 1
      let off = Swift.zip(path, order).filter { $1 && !Solver.agrees($0) }.count; if off == 0 { right += 1 } else { wrong.append("\(s.id(h)) \(off) of \(path.count)") }
      if (t.p.size?.width ?? 0) > tw + 20 { grew += 1 }; if order.allSatisfy({ $0 }), Swift.zip(path, sizes).contains(where: { ($0.p.size?.width ?? 0) > $1.width + 1 }) || path.first?.sizing(0) != .hug { whole += 1 }
      // Where the window and a fresh read of the design don't agree, what the file said before tells which one is right for layers that had no reason to change.
      func parts(_ n: Node) -> [CGFloat] { let z = n.p.size ?? .zero, t = n.p.transform ?? .identity; return [z.width, z.height, t.a, t.b, t.c, t.d, t.tx, t.ty] }
      let now = flat(h), fresh = flat(try s.layer(h.index)); if now.count != fresh.count { wrong.append("\(s.id(h)) other layers: shown \(now.count), read \(fresh.count)"); kinds["other layers", default: 0] += 1 }
      else { let mine = Set(path.map(ObjectIdentifier.init) + [ObjectIdentifier(t)]); var told = false
        for (a, b) in Swift.zip(now, fresh) { let d = Swift.zip(parts(a), parts(b)).map { abs($0 - $1) }.max()!; if d > 0 { tiny += 1; far = max(far, d) } }
        for (q, (a, b)) in Swift.zip(now, fresh).enumerated() where say(a) != say(b) { let w = was.count == now.count ? was[q] : "?", seated = a.parent.map { p in mine.contains(ObjectIdentifier(p)) } == true
          let kind = "\(a.p.type ?? "") \(mine.contains(ObjectIdentifier(a)) ? "around the text" : seated ? "beside it" : "elsewhere"), \(say(a) == w ? "shown as before, read changed" : say(b) == w ? "read as before, shown changed" : "both changed")\(a.p.visible == false ? ", hidden" : "")"
          kinds[kind, default: 0] += 1; if !told { told = true; wrong.append("\(s.id(h)) #\(q) of \(now.count) \(kind)\n   before \(w)\n   shown  \(say(a))\n   read   \(say(b))") } } }
      _ = s.revert(st, g.archive); if s.doc.edits.filter({ !$0.value.isEmpty }) == bytes.filter({ !$0.value.isEmpty }), Swift.zip(path, sizes).allSatisfy({ $0.p.size == $1 }) { undone += 1 } else { wrong.append("\(s.id(h)) undo") } } } } }
  print("changed", tried, "texts, copies deep:", levels.sorted { $0.key < $1.key }.map { "\($0.key): \($0.value)" }, "text got wider", grew, "frames in order", right, "frame around it took part", whole, "undone", undone, "not possible", closed, String(format: "slowest %.0f ms", slow))
  print("layers whose numbers differ at all between window and design:", tiny, "by at most", far)
  for (k, n) in kinds.sorted(by: { $0.value > $1.value }) { print("  ", n, k) }; print(wrong.isEmpty ? "PASS" : "FAIL"); wrong.prefix(8).forEach { print($0) } }
