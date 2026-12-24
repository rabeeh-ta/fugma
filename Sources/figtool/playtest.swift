import CoreGraphics
import Foundation
import FigCodec
import ImageIO

/// figtool file playtest seconds [folder] : plays screens of a file the way a person would, and checks that the design is left alone
func playTest(_ url: URL, _ seconds: Double, _ out: String?) throws {
  let g = try Engine(url), s = g.scene; var ok = 0, bad = 0, r = SystemRandomNumberGenerator(); func check(_ y: Bool, _ t: @autoclosure () -> String) { if y { ok += 1 } else { bad += 1; print("FAIL", t()) } }
  check(Node.copiesFollowMoves(), "what is drawn doesn't follow a scroll")
  var starts: [(Int, Start)] = []; for p in s.pages.indices { for f in s.flows(p) { starts.append((p, f)) } }
  print("\(s.pages.count) pages, \(starts.count) starting points"); let before = s.doc.edits.count, end = Date().addingTimeInterval(seconds)
  var tops: [(Int, Int)] = starts.map { ($0.0, $0.1.screen) }; for p in s.pages.indices { func look(_ i: Int) { for k in s.inside(i) { if s.kind(k) == "FRAME" { tops.append((p, k)) } else if s.kind(k) == "SECTION" { look(k) } } }; look(s.pages[p]) }
  func ms(_ f: () throws -> Void) rethrows -> Double { let t = Date(); try f(); return Date().timeIntervalSince(t) * 1000 }
  func draw(_ st: Stage, _ q: CGRect) -> [UInt8] { guard q.width >= 1, q.height >= 1, let im = g.painter.render(st.page, q, scale: min(1, 900 / max(q.width, q.height))) else { return [] }; return im.dataProvider?.data.map { [UInt8]($0 as Data) } ?? [] }
  func save(_ st: Stage, _ n: String) { guard let out, let im = g.painter.render(st.page, CGRect(origin: .zero, size: CGSize(width: st.size.width, height: min(st.size.height, 1200))), scale: 0.6), let d = CGImageDestinationCreateWithURL(URL(fileURLWithPath: out).appendingPathComponent(n + ".png") as CFURL, "public.png" as CFString, 1, nil) else { return }; CGImageDestinationAddImage(d, im, nil); CGImageDestinationFinalize(d) }
  var opened: [Double] = [], swapped: [Double] = [], asked: [Double] = [], screens = 0, links = 0, states = 0, same = 0, back = 0, away = 0, lost = 0, overs = 0, rooms = 0, waits = 0, seen: [String: Int] = [:], shots = 0, noHolder: [String: Int] = [:], loose = 0
  func words(_ n: Node) -> [String] { n.p.visible == false ? [] : (n.p.type == "TEXT" ? [n.p.text ?? ""] : []) + n.children.flatMap(words) }; var wordy = 0, lostWords = 0
  var queue = Array(starts.map { ($0.0, $0.1.screen) }.prefix(12)) + tops.shuffled(using: &r)
  while Date() < end, let (p, i) = queue.first { queue.removeFirst()
    try autoreleasepool {
      var st: Stage!; opened.append(try ms { st = try g.sync { try Stage(s, screen: i, ground: s.pages[p]) } }); screens += 1
      _ = draw(st, CGRect(origin: .zero, size: CGSize(width: st.size.width, height: min(st.size.height, 1200))))
      var found: [(Node, Link, Link.Action)] = [], n = 0; let look = Date()
      st.each { k in guard n < 4000 else { return false }; n += 1; if ["TEXT", "INSTANCE", "FRAME", "SYMBOL"].contains(k.p.type) || !k.hasChildren { for l in st.links(k) { for a in l.actions { found.append((k, l, a)); seen["\(l.event) \("\(a.kind)".prefix(5))", default: 0] += 1; if l.event == .wait { waits += 1 } } } }; if st.room(k) != nil { rooms += 1 }; return k.p.type != "BOOLEAN_OPERATION" }
      asked.append(Date().timeIntervalSince(look) * 1000 / Double(max(n, 1))); links += found.count
      if shots < 4, found.contains(where: { if case .state = $0.2.kind { return true }; return false }) { save(st, "\(shots)-before") }
      for (k, _, a) in found.shuffled(using: &r).prefix(14) { guard Date() < end, let to = a.target else { continue }
        switch a.kind {
        case .state:
          guard let c = st.holder(k, to) else { lost += 1; continue }; guard c.parent?.children.contains(where: { $0 === c }) == true else { continue }
          let was = st.state(c)!; if was == to { same += 1; continue }; let q = st.area(c); guard q.width > 1, q.height > 1, q.width * q.height < 4_000_000 else { continue }
          let words0 = Set(words(c)); let a0 = draw(st, q); var x: (node: Node, area: CGRect)?; swapped.append(try ms { x = try st.show(c, to) }); guard let y = x else { check(false, "state of #\(c.index) on #\(i)"); continue }
          if y.area != q { loose += 1 }
          let now = Set(words(y.node)); wordy += words0.isEmpty ? 0 : 1; if !words0.isEmpty, !now.isEmpty, now.isDisjoint(with: words0) { lostWords += 1; if lostWords < 5 { print("  words lost: #\(c.index) on #\(i), \(was) to \(to), \(words0.count) texts") } }
          check(st.state(y.node) == to, "#\(c.index) shows the wrong state"); let a1 = draw(st, q); if a1 != a0 { states += 1 }
          if shots < 4, a1 != a0, q.width * q.height > 4000 { save(st, "\(shots)-after"); print("  shot \(shots): screen #\(i) at \(q)"); shots += 1 }
          guard let z = try st.show(y.node, was) else { check(false, "back"); continue }; let a2 = draw(st, q); check(a2 == a0, "#\(c.index) on #\(i) doesn't look the same after going back"); back += 1; _ = z
        case .go: if s.screen(of: to) == to { away += 1 }; if s.parent(to).map({ ["CANVAS", "SECTION"].contains(s.kind($0)) }) == true, queue.count < 4000 { queue.insert((p, to), at: 0); if queue.count > 6 { queue.swapAt(0, Int.random(in: 0..<queue.count)) } }
        case .over, .swap: let o = try st.open(to, view: CGRect(origin: .zero, size: st.size), from: k, offset: a.offset); check(st.page.children.last === o.node, "over"); if overs < 2 { save(st, "over-\(overs)") }; overs += 1; st.close(); check(st.page.children.count == 1, "closed")
        default: break } }
      st.each { k in if let m = st.room(k) { let q = k.pageFrame, a0 = draw(st, q); if st.scroll(k, to: CGPoint(x: m.width, y: m.height)) != nil { _ = st.scroll(k, to: .zero); check(draw(st, q) == a0, "scrolling back in #\(k.index)") } ; return false }; return Date() < end }
    } }
  check(s.doc.edits.count == before && !s.doc.hasChanges, "the design changed")
  func mid(_ l: [Double]) -> String { let q = l.sorted(); return q.isEmpty ? "none" : String(format: "middle %.2f, slowest %.2f ms", q[q.count / 2], q.last!) }
  print("\(screens) screens, \(links) links, \(states) states that look different, \(back) back, \(loose) of another size, \(same) already so, \(lost) with nowhere to show, \(away) to screens, \(overs) over, \(rooms) scrolling, \(waits) timed")
  print("\(wordy) states with words, \(lostWords) lost all of them"); print("open: \(mid(opened))   change state: \(mid(swapped))   find links per layer: \(mid(asked))"); print(seen.sorted { $0.value > $1.value }.map { "\($0.value) \($0.key)" }.joined(separator: ", ")); print("\(ok) passed, \(bad) failed")
}
/// figtool file under node x y : the layers under a point of a screen, with their links
func under(_ url: URL, _ i: Int, _ x: Double, _ y: Double) throws {
  let g = try Engine(url), s = g.scene, st = try Stage(s, screen: i, ground: s.pages[0])
  func tree(_ n: Node, _ d: Int) { print(String(repeating: "  ", count: d) + "#\(n.index) \(n.p.type ?? "") '\(n.p.name ?? "")' seen \(n.p.visible ?? true) \(n.p.size ?? .zero) at \(n.p.transform?.tx ?? 0),\(n.p.transform?.ty ?? 0) fills \(n.p.fills?.count ?? -1) geo \(n.p.fillGeo?.count ?? -1)/\(n.p.strokeGeo?.count ?? -1) shows \(s.component(of: n) ?? -1)"); if d < 7 { for k in n.children { tree(k, d + 1) } } }
  if CommandLine.arguments.count > 6 {    // the links at rest, and after each of these events
    func say(_ t: String) { print(t); for w in st.ways(CGPoint(x: x, y: y)).prefix(1) { for n in w { let l = st.links(n); if !l.isEmpty || n.p.type == "INSTANCE" { print("  #\(n.index) shows \(s.component(of: n) ?? -1)", l.map { "\($0.event) \($0.actions.map { "\("\($0.kind)".prefix(5)) \($0.target ?? -1)" })" }) } } } }
    say("rest"); for e in CommandLine.arguments.dropFirst(6) { b: for w in st.ways(CGPoint(x: x, y: y)).prefix(1) { for n in w { if let t = st.links(n).first(where: { "\($0.event)" == e })?.actions.first?.target, let c = st.holder(n, t) { _ = try st.show(c, t); break b } } }; say(e) }; return }
  a: for w in st.ways(CGPoint(x: x, y: y)) { for n in w { for l in st.links(n) where l.event == .hover { if let t = l.actions.first?.target, let c = st.holder(n, t) { print("BEFORE"); tree(c, 0); if let z = try st.show(c, t) { print("AFTER"); tree(z.node, 0) }; break a } } } }
  for w in st.ways(CGPoint(x: x, y: y)) { print("way"); for n in w { print("  #\(n.index) \(n.p.type ?? "") clips \(n.clips) stack \(n.p.stack ?? 0) reversed \(n.p.flow?.reversed ?? false) at \(n.pageFrame) kids \(n.children.count)", st.links(n).map { "\($0.event) \($0.actions.map { "\("\($0.kind)".prefix(5)) \($0.target ?? -1)" })" }) } }
}
/// figtool file texts node… : the words inside these layers
func texts(_ url: URL, _ l: [Int]) throws { let s = try Engine(url).scene; for i in l { let n = try s.layer(i); func w(_ n: Node) -> [String] { (n.p.type == "TEXT" ? ["\(n.p.text ?? "") (\(n.p.name ?? ""))"] : []) + n.children.flatMap(w) }; print("#\(i)", s.title(i), w(n)) } }
/// figtool file exits [most] : screens with the most links to other screens, with where those links are
func exits(_ url: URL, _ most: Int) throws { let g = try Engine(url), s = g.scene; var l: [(Int, Int, Int, String)] = []
  for p in s.pages.indices { func look(_ i: Int) { for k in s.inside(i) { if s.kind(k) == "SECTION" { look(k) } else if s.kind(k) == "FRAME", l.count < 400 { guard let st = try? Stage(s, screen: k, ground: s.pages[p]) else { continue }; var n = 0, c = 0, at = ""; st.each { q in c += 1; for x in st.links(q) where x.event == .click { for a in x.actions { if case .go = a.kind, let t = a.target, s.screen(of: t) != k { n += 1; if n < 3 { at += " \(Int(q.pageFrame.midX)),\(Int(q.pageFrame.midY))>\(t) \(a.move)" } } } }; return c < 1500 }; if n > 0 { l.append((n, k, p, at)) } } } }; if l.count < 400 { look(s.pages[p]) } }
  for x in l.sorted(by: { $0.0 > $1.0 }).prefix(most) { print("\(x.0) links on #\(x.1) page \(x.2):\(x.3)") } }
/// figtool file playtiles node [folder] : squares of a played screen, drawn the way the window does, against one drawing
func playTiles(_ url: URL, _ i: Int, _ out: String?) throws {
  let g = try Engine(url), s = g.scene, st = try g.sync { try Stage(s, screen: i, ground: s.pages[0]) }; let lock = NSLock(); var got: [(Int, Int, CGImage)] = [], left = 0; let done = DispatchSemaphore(value: 0)
  func round(_ name: String) { left = 24; got = []; for y in 0..<4 { for x in 0..<6 { g.tile(st.page, CGRect(x: x * 256, y: y * 256, width: 256, height: 256).insetBy(dx: -0.5, dy: -0.5), scale: 2, live: { true }) { t in if case .final(let im) = t { lock.lock(); got.append((x, y, im)); left -= 1; if left == 0 { done.signal() }; lock.unlock() } } } }
    done.wait(); var line = ""
    for (x, y, im) in got.sorted(by: { ($0.1, $0.0) < ($1.1, $1.0) }) { let r = g.sync { g.painter.render(st.page, CGRect(x: x * 256, y: y * 256, width: 256, height: 256).insetBy(dx: -0.5, dy: -0.5), scale: 2) }!
      let a = [UInt8](im.dataProvider!.data! as Data), b = [UInt8](r.dataProvider!.data! as Data); var n = 0, w = 0; for k in 0..<min(a.count, b.count) { let d = abs(Int(a[k]) - Int(b[k])); if d > 2 { n += 1; w = max(w, d) } }; line += n == 0 ? " ." : " \(n)/\(w)"; if x == 5 { line += "\n" }
      if let out, y == 2, x == 2, let d = CGImageDestinationCreateWithURL(URL(fileURLWithPath: out + "/tile-\(name).png") as CFURL, "public.png" as CFString, 1, nil) { CGImageDestinationAddImage(d, im, nil); CGImageDestinationFinalize(d) } }
    print(name + "\n" + line) }
  round("fresh"); round("again")
}
