import Foundation
import CoreGraphics
import FigCodec

/// Checks for frames that arrange their own layers.
struct LayoutCheck {
  let zip: Archive, doc: FigDocument, scene: Scene
  func run(_ a: [String]) throws -> Bool {
    switch a[2] {
    case "layoutsurvey": try survey()
    case "layoutcheck": try check(false); try check(true)
    case "layoutshow": for i in a[3...] { print(Solver.show(try scene.layer(Int(i)!))); print("   file:", try scene.fields(Int(i)!, ["stackWrap", "stackCounterSpacing", "stackSpacing", "stackLayoutVersion", "stackCounterAlignContent", "parameterConsumptionMap", "variableConsumptionMap"])) }
    case "layoutslow": let page = try scene.page(Int(a[4])!); defer { withExtendedLifetime(page) {} }; guard let n = Arranging(zip, doc, scene).all(page).first(where: { $0.index == Int(a[3])! }) else { print("not on that page"); return true }; for _ in 0..<(a.count > 5 ? Int(a[5])! : 8) { let t = Date(), s = try scene.change([(n, [.visible(false)])]); print("hide", ms(t), "layers", s.count, s.changed.count); let u = Date(); _ = scene.revert(s); print("back", ms(u)) }
      let u = n.parent!; print(Solver.show(u).prefix(3000)); let t = Date(); _ = scene.arranges(u); print("judge", ms(t))
    case "holdcheck": try holds()
    case "flowtest": try settings(Int(a[3])!, a[4], a.count > 5 ? Int(a[5])! : 60)
    case "flowkeep": try outlast(a[1], Int(a[3])!, a[4], a.count > 5 ? Int(a[5])! : 40)
    case "droptest": try drops(Int(a[3])!, a.count > 4 ? Int(a[4])! : 80)
    case "layouttest": try edits(Int(a[3])!, a[4], a.count > 5 ? Int(a[5])! : 200)
    default: return false }
    return true
  }
  /// Copies of components that were resized, against resizing the component: the file has the answer for both.
  func holds() throws {
    var all = 0, ok = 0, layers = 0, right = 0, why: [String: (Int, [String])] = [:]
    try pages(hidden: false) { n, _ in
      guard n.p.type == "INSTANCE", (n.p.stack ?? 0) == 0, abs((n.p.factor ?? 1) - 1) < 1e-6, let g = n.p.swapped ?? n.p.symbol, let z = n.p.size, let i = scene.index(g) else { return }
      let main = try scene.layer(i), k = main.children, l = n.children; guard (main.p.stack ?? 0) == 0, let m = main.p.size, abs(m.width - z.width) > 0.5 || abs(m.height - z.height) > 0.5, k.count == l.count, !k.isEmpty else { return }
      let (_, moved) = scene.layout(main, width: z.width, height: z.height); all += 1; var good = true
      for (a, b) in Swift.zip(k, l) { guard a.p.visible != false, b.p.visible != false, a.p.type == b.p.type, let was = b.p.size else { continue }
        let q = moved.first { $0.node === a }, s = q?.size ?? a.p.size ?? .zero, t = q?.at ?? a.p.transform ?? .identity, u = b.p.transform ?? .identity; layers += 1
        if abs(s.width - was.width) < 0.05, abs(s.height - was.height) < 0.05, abs(t.tx - u.tx) < 0.05, abs(t.ty - u.ty) < 0.05 { right += 1 } else { good = false
          let w = "\(a.p.type ?? "") across \(a.p.flow?.across ?? 0) down \(a.p.flow?.down ?? 0)\(abs(t.b) > 1e-6 ? " turned" : "")"; why[w, default: (0, [])].0 += 1; if why[w]!.1.count < 2 { why[w]!.1.append("#\(n.index)/#\(a.index) \(m)->\(z): \(s) at \(t.tx),\(t.ty) file \(was) at \(u.tx),\(u.ty)") } } }
      if good { ok += 1 } }
    print("resized copies: \(all), all contents where the file has them: \(ok) | layers: \(layers), right: \(right)"); for (k, v) in why.sorted(by: { $0.value.0 > $1.value.0 }).prefix(12) { print(v.0, k, v.1) }
  }
  /// Undo of rearranged frames after their page was left, and the same changes brought back from saved work.
  func outlast(_ path: String, _ pg: Int, _ out: String, _ rounds: Int) throws {
    let h = Arranging(zip, doc, scene), t = Arranging.Tally(); var rng = SystemRandomNumberGenerator(), page = try scene.page(pg), done: [String: Int] = [:], refused = 0, steps: [Step] = [], inside = 0
    let dir = URL(fileURLWithPath: out), design = URL(fileURLWithPath: path).resolvingSymlinksInPath(), first = h.signature(scene, page), here = page.index
    SavedWork.folder = dir.appendingPathComponent("work"); try? FileManager.default.removeItem(at: SavedWork.folder); try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    var work: SavedWork? = SavedWork(design, zip)
    let live = h.all(page).filter { scene.seated($0) && scene.obstacle($0) == nil && $0.p.visible != false && $0.p.type != "SYMBOL" && $0.parent.map { scene.arranges($0) } == true }.shuffled(using: &rng)
    let homes = live.compactMap(\.parent).filter { !$0.isGroup && $0.p.type != "INSTANCE" && scene.obstacle(into: $0) == nil }, words = live.filter { n in n.p.type == "TEXT" && (try? scene.textModel(n.index)).map { !$0.hasLists && !$0.trims && $0.missingFonts.isEmpty } == true }
    for k in 0..<rounds {
      let n = k % 4 == 0 ? words.randomElement(using: &rng) : live.randomElement(using: &rng); guard let n, !scene.isGone(n.index), let q = n.parent else { continue }
      do {
        let what = ["longer text", "hidden", "gap", "dropped elsewhere"][k % 4], f: () throws -> Step = { [self] in
          switch k % 4 {
          case 0: var m = try scene.textModel(n.index); m.replace(m.chars.count..<m.chars.count, with: " and some more words that need room", style: m.ids.last ?? 0); if let l = TextLayout(m) { m.box = l.size }; return try scene.changeText(n) { try $0.write(n, m) }
          case 1: return try scene.change([(n, [.visible(false)])])
          case 2: return try scene.change([(q, [.flow(.gap(CGFloat(k)))])])
          default: let to = homes.randomElement(using: &rng)!; return try scene.drop([n], into: to, at: 0, by: .zero, copy: k % 8 == 7).0 } }
        // Half of them as an agent makes them, inside one recorded step.
        let s = k % 3 == 0 ? try scene.recorded { _ = try f() } : try f(); steps.append(s); done[what, default: 0] += 1; if s.changed.contains(where: \.insideInstance) { inside += 1 }
        let r = scene.reach(s); t.check("\(what) #\(n.index) stays on its page", r.pages == [here] || r.pages.isEmpty); _ = try work!.save(doc.changes, images: zip.added)
      } catch is Refusal { refused += 1 } }
    let changed = h.signature(scene, page), bytes = doc.edits.filter { !$0.value.isEmpty }
    scene.loosenSteps(); t.check("steps let go of their layers", steps.allSatisfy(\.isLoose)); page = try scene.page(pg); t.check("the page is the same when opened again", h.agree(h.signature(scene, page), changed))
    var back: [Step] = []; for s in steps.reversed() { back.append(scene.revert(s)) }
    for (i, d) in doc.edits.sorted(by: { $0.key < $1.key }).filter({ i, d in i < doc.nodes.count ? doc.message[doc.nodes[i]] != d : !d.isEmpty }).prefix(4) { print("  still changed: #\(i) \(scene.guid(of: i)) of \(doc.nodes.count), \(d.count) bytes, by", steps.indices.filter { scene.reach(steps[$0]).pages.isEmpty == false && steps[$0].touches(i) }) }
    t.check("all undone after leaving the page", !doc.hasChanges && doc.encodeMessage() == doc.message); page = try scene.page(pg); t.check("undone page is the first one", h.signature(scene, page) == first)
    for s in back.reversed() { _ = scene.revert(s) }; t.check("all done again", doc.edits.filter { !$0.value.isEmpty } == bytes); page = try scene.page(pg); t.check("and looks the same", h.agree(h.signature(scene, page), changed))
    _ = try work!.save(doc.changes, images: zip.added); work = nil      // as after a crash
    let a = dir.appendingPathComponent("a.fig"), b = dir.appendingPathComponent("b.fig"); try scene.export(from: zip, to: a)
    let z = try Archive(design), s2 = try Scene(FigDocument(canvas: z.view("canvas.fig")!))
    if let f = SavedWork.find(design, z).first { try s2.restore(f, z); try s2.export(from: z, to: b); t.check("saved work exports the same file", FileManager.default.contentsEqual(atPath: a.path, andPath: b.path)); t.check("restored page is the same", h.agree(h.signature(s2, try s2.page(pg)), changed)); try SavedWork(f).discard() } else { t.check("saved work found", false) }
    try? FileManager.default.removeItem(at: dir)
    print("done:", done, "refused:", refused, "| moved layers inside component copies:", inside, "| records changed:", bytes.count); print(t.bad == 0 ? "PASS" : "FAIL", "checks passed:", t.ok, "failed:", t.bad)
  }
  /// Drags layers past their neighbours, into other frames and out of them, as the canvas does it.
  func drops(_ pg: Int, _ rounds: Int) throws {
    let page = try scene.page(pg), h = Arranging(zip, doc, scene), t = Arranging.Tally(); var rng = SystemRandomNumberGenerator(), done: [String: Int] = [:], refused: [String: Int] = [:], slow = 0.0
    let all = h.all(page), seated = all.filter { scene.seated($0) && scene.obstacle($0) == nil && $0.p.visible != false && $0.p.type != "SYMBOL" }, stacks = all.filter { scene.arranges($0) && !$0.isGroup && scene.obstacle(into: $0) == nil && $0.p.type != "INSTANCE" && $0.p.visible != false }
    let loose = all.filter { $0.p.type == "FRAME" && !$0.isGroup && !$0.arranges && scene.obstacle(into: $0) == nil }
    func mid(_ n: Node, _ x: CGFloat, _ y: CGFloat) -> CGPoint { let f = n.pageFrame; return CGPoint(x: f.minX + f.width * x, y: f.minY + f.height * y) }
    for k in 0..<rounds { guard let n = seated.first(where: { $0.index == Self.only }) ?? seated.randomElement(using: &rng), let home = n.parent else { break }
      let was = doc.edits.filter { !$0.value.isEmpty }, copy = k % 4 == 3; var to = home, at = CGPoint.zero, want: Node?, after = false
      switch k % 3 {
      case 0: let l = home.children.filter { $0 !== n && $0.p.visible != false && $0.p.absolute != true && $0.p.size != nil }; guard let o = l.randomElement(using: &rng), scene.arranges(home) else { continue }
        after = .random(using: &rng); want = o; at = mid(o, home.p.stack == 1 ? (after ? 0.9 : 0.1) : 0.5, home.p.stack == 2 ? (after ? 0.9 : 0.1) : 0.5)
      case 1: guard let o = stacks.randomElement(using: &rng) else { continue }; to = o; at = mid(o, 0.4, 0.4)
      default: guard let o = loose.randomElement(using: &rng) else { continue }; to = o; at = mid(o, 0.5, 0.5) }
      do {
        let d = to.arranges ? scene.spot(in: to, at: at, moving: [n]) : (to.children.count, (at, at)); guard let d else { continue }
        let place = n.pageFrame.origin, t0 = Date(), (s, l) = try scene.drop([n], into: to, at: d.0, by: CGPoint(x: 7, y: 5), copy: copy); let took = Date().timeIntervalSince(t0) * 1000; if took > 16 { print("  \(String(format: "%.1f", took)) ms: #\(n.index) into #\(to.index)\(copy ? ", copied" : ""), \(s.count) records") }; slow = max(slow, took); let m = l[0], name = ["past a neighbour", "into a frame", "out by hand"][k % 3] + (copy ? ", copied" : ""); done[name, default: 0] += 1
        t.check("\(name) #\(n.index): in the right frame", m.parent === to && (copy == (m !== n)))
        if to.arranges { t.check("\(name) #\(n.index) into #\(to.index): in order (\(Solver.off(to) ?? ""))", scene.arranges(to)) } else { let f = m.pageFrame.origin; t.check("\(name) #\(n.index): lands where it was let go", abs(f.x - place.x - 7) < 0.05 && abs(f.y - place.y - 5) < 0.05) }
        // Lines with layers on them also have layers above and below, so only single rows and columns are compared. A thin line has no sides to tell apart.
        if let want, let z = want.p.size, (to.p.stack == 1 ? z.width : z.height) > 1, to.p.flow?.wrap != true { let i = to.children.firstIndex { $0 === m } ?? -1, j = to.children.firstIndex { $0 === want } ?? -1; t.check("\(name) #\(n.index): on the side it was dropped", after ? i > j : i < j) }
        if !copy, home !== to, home.arranges, !home.children.isEmpty, !scene.arranges(home) { print(Solver.show(home)) }; if !copy, home !== to, home.arranges { t.check("\(name) #\(n.index): the frame it left closed up", home.children.isEmpty || scene.arranges(home)) }
        _ = scene.revert(s); t.check("undo \(name) #\(n.index)", doc.edits.filter { !$0.value.isEmpty } == was && n.parent === home)
      } catch let r as Refusal { refused[r.message, default: 0] += 1 } }
    t.check("nothing left behind", !doc.hasChanges); print("drops:", done, "\nrefused:", refused, String(format: "| slowest %.1f ms", slow)); print(t.bad == 0 ? "PASS" : "FAIL", "checks passed:", t.ok, "failed:", t.bad)
  }
  /// TERN_ONLY=index repeats a test on one layer, and shows the frames around it after each change.
  static let only = ProcessInfo.processInfo.environment["TERN_ONLY"].flatMap(Int.init)
  func around(_ what: String, _ n: Node) { guard Self.only != nil else { return }; print("--", what); var k = n.parent, i = 0; while let q = k, i < 6 { print(Solver.show(q).split(separator: "\n").map { String($0.prefix(260)) }.joined(separator: "\n")); k = q.parent; i += 1 } }
  /// Turns auto layout on and off and changes its settings, then saves and reopens.
  func settings(_ pg: Int, _ out: String, _ rounds: Int) throws {
    let page = try scene.page(pg), h = Arranging(zip, doc, scene), t = Arranging.Tally(); var rng = SystemRandomNumberGenerator(), refused: [String: Int] = [:], done = 0, slow = 0.0, slow2 = 0.0, steps: [Step] = [], worst = ""
    let start = h.signature(scene, page), all = h.all(page), frames = all.filter { $0.p.type == "FRAME" && !$0.isGroup && !$0.children.isEmpty && scene.obstacle($0) == nil && $0.p.visible != false }
    for _ in 0..<rounds { guard let n = frames.first(where: { $0.index == Self.only }) ?? frames.randomElement(using: &rng), !scene.isGone(n.index) else { continue }
      if n.arranges, !scene.arranges(n) { continue }
      let was = doc.edits.filter { !$0.value.isEmpty }, kid = n.children.randomElement(using: &rng)!, v = CGFloat(Int.random(in: 0...40, using: &rng)), d = Int.random(in: 0...1, using: &rng)
      let c: (Node, FlowChange) = [(n, .gap(v)), (n, .pads([v, nil, v / 2, 3])), (n, .direction(Int.random(in: 0...2, using: &rng))), (n, .between(true)), (n, .align(main: 1, cross: 2)), (n, .wrap(true)), (n, .size(d, n.sizings(d).randomElement(using: &rng)!)), (kid, .size(d, kid.sizings(d).randomElement(using: &rng)!)), (kid, .absolute(true)), (kid, .limits(d, least: 20, most: 300))].randomElement(using: &rng)!
      let go = !n.arranges ? (n, FlowChange.start) : c
      do { let t0 = Date(), s = try scene.change([(go.0, [.flow(go.1)])]), ms = Date().timeIntervalSince(t0) * 1000; if ms > slow { slow = ms; worst += " | \(String(format: "%.1f", ms)) ms: \(go.1) #\(go.0.index), \(s.count) layers" }; done += 1
        if n.arranges, !scene.arranges(n) { print(Solver.show(n)) }; if n.arranges { t.check("\(go.1) #\(go.0.index): frame #\(n.index) in order (\(Solver.off(n) ?? ""))", scene.arranges(n)) }
        if case .size(let e, let how) = go.1 { t.check("\(go.1) #\(go.0.index) took hold", go.0.sizing(e) == how) }
        let back = scene.revert(s); t.check("undo \(go.1) #\(go.0.index)", doc.edits.filter { !$0.value.isEmpty } == was); _ = back; let t1 = Date(), s3 = try scene.change([(go.0, [.flow(go.1)])]), m2 = Date().timeIntervalSince(t1) * 1000; if m2 > slow2 { slow2 = m2; worst += " | when repeated \(String(format: "%.1f", m2)) ms: \(go.1) #\(go.0.index), \(s3.count) layers" }; steps.append(s3)
      } catch let r as Refusal { refused[r.message, default: 0] += 1 } }
    let end = h.signature(scene, page), aimed = Set(doc.edits.keys); try scene.export(from: zip, to: URL(fileURLWithPath: out))
    let d2 = try FigDocument(canvas: Archive(URL(fileURLWithPath: out)).read("canvas.fig")!), s2 = try Scene(d2), p2 = try s2.page(pg), again = h.signature(s2, p2); t.check("reopened page is the same", h.agree(end, again))
    if !h.agree(end, again) { for (x, y) in Swift.zip(end, again) where !h.alike(x, y) { print("  in Tern ", x, "\n  reopened", y); break } }
    t.check("only intended layers changed", doc.nodes.indices.allSatisfy { d2.message[d2.nodes[$0]] == doc.message[doc.nodes[$0]] || aimed.contains($0) || scene.onlyTidied($0, d2.message.subdata(in: d2.nodes[$0])) })
    // Reopened frames are still in order, so another app that arranges them gets the same picture.
    var odd = 0; for n in h.all(p2) where n.arranges && aimed.contains(n.index) && n.p.visible != false && !s2.arranges(n) && scene.arranges((all.first { $0.index == n.index }) ?? n) { odd += 1 }; t.check("\(odd) reopened frames out of order", odd == 0)
    for s in steps.reversed() { _ = scene.revert(s) }; t.check("undoing everything gives the original", !doc.hasChanges && h.signature(scene, page) == start && doc.encodeMessage() == doc.message)
    print("changes:", done, "refused:", refused, "| slowest \(String(format: "%.1f", slow)) ms:", worst); print(t.bad == 0 ? "PASS" : "FAIL", "checks passed:", t.ok, "failed:", t.bad)
  }
  /// Changes layers in frames that arrange them, then changes them back by hand. The file's own values are the answer to compare with.
  func edits(_ pg: Int, _ out: String, _ rounds: Int) throws {
    let page = try scene.page(pg), h = Arranging(zip, doc, scene), t = Arranging.Tally(); var rng = SystemRandomNumberGenerator()
    let all = h.all(page); var start: [String] = [], screen = page
    func shown(_ n: Node) -> Bool { var k: Node? = n; while let q = k { if q.p.visible == false { return false }; k = q.parent }; return true }
    func deep(_ n: Node) -> Int { var d = 0, k = n.parent; while let q = k { d += 1; k = q.parent }; return d }
    let seated = all.filter { scene.seated($0) && scene.obstacle($0) == nil && shown($0) && $0.parent.map { scene.arranges($0) } == true }
    print("layers on page:", all.count, "| in frames with auto layout:", seated.count, "| deepest:", seated.map(deep).max() ?? 0)
    var times: [String: [(Double, Int, Int)]] = [:], done: [String: Int] = [:], refused: [String: Int] = [:], keep: [Step] = [], kept = 0
    func bytes() -> [Int: Data] { doc.edits.filter { !$0.value.isEmpty } }
    /// One change: timed, only what differs is rewritten, frames around it still in order, and undone without a trace.
    func act(_ name: String, _ n: Node, _ aim: [Node], _ f: () throws -> Step) throws -> Step {
      var up: [Node] = [], k = n.parent; while let q = k { if q.arranges, scene.arranges(q) { up.append(q) }; k = q.parent }
      let was = bytes(), sig = h.signature(scene, screen)
      let t0 = Date(), s = try f(), dt = Date().timeIntervalSince(t0) * 1000
      times[name, default: []].append((dt, deep(n), n.index)); done[name, default: 0] += 1; kept += s.kept.isEmpty ? 0 : 1
      for q in up where !scene.isGone(q.index) { t.check("\(name) #\(n.index): frame #\(q.index) in order (\(Solver.off(q) ?? ""))", scene.arranges(q)) }
      let now = h.signature(scene, screen); func line(_ l: [String]) -> [String: String] { Dictionary(l.map { ($0.split(separator: "|", maxSplits: 1).first.map(String.init) ?? "", $0) }, uniquingKeysWith: { a, _ in a }) }
      let x = line(sig), y = line(now), aims = Set(aim.map(\.index))
      for (i, d) in bytes() where was[i] != d && i < doc.nodes.count && !aims.contains(i) && was[i] == nil {
        let g = scene.heads[i].guid.description; if d == doc.message.subdata(in: doc.nodes[i]) { t.check("\(name) #\(n.index): #\(i) rewritten for nothing", false) } else if x[g] == y[g], x[g] != nil { let q = s.changed.first { $0.index == i }, o = try old.layer(i).p; func far(_ a: CGFloat?, _ b: CGFloat?) -> Bool { abs((a ?? 0) - (b ?? 0)) > 0.009 }
          // Its place on the page may be the same because the frame around it moved the other way.
          if let q, !far(q.p.size?.width, o.size?.width), !far(q.p.size?.height, o.size?.height), !far(q.p.transform?.tx, o.transform?.tx), !far(q.p.transform?.ty, o.transform?.ty) { still += 1; if still < 9 { print("  same values: \(name) #\(n.index) rewrote #\(i)", q.p.type ?? "", q.p.size ?? .zero, q.p.transform ?? .identity) } } } }
      let back = scene.revert(s); t.check("undo \(name) #\(n.index)", h.signature(scene, screen) == sig && bytes() == was); return scene.revert(back)
    }
    var still = 0; let old = try Scene(FigDocument(canvas: zip.view("canvas.fig")!))
    func home(_ what: String, _ n: Node) { let now = h.signature(scene, screen); let ok = h.agree(now, start)
      t.check("\(what) and back #\(n.index)", ok); if !ok, shownBad < 6 { shownBad += 1; for (x, y) in Swift.zip(start, now) where !h.alike(x, y) { print("  was", x, "\n  now", y); break } } }
    var shownBad = 0
    for k in 0..<rounds {
      guard let n = (k % 3 == 0 ? seated.filter { $0.p.type == "TEXT" } : k % 5 == 0 ? seated.filter { $0.hasChildren && $0.p.type != "INSTANCE" } : seated).randomElement(using: &rng).map({ r in seated.first { $0.index == Self.only } ?? r }) else { continue }
      screen = n; while let q = screen.parent, q !== page { screen = q; if q.parent?.p.type == "SECTION" { break } }; start = h.signature(scene, screen)
      var steps: [Step] = []
      do {
        if n.p.type == "TEXT", k % 2 == 0 {
          var m = try scene.textModel(n.index); let old = m; if m.hasLists || m.trims || !m.missingFonts.isEmpty { refused["text Tern can't lay out", default: 0] += 1; continue }
          guard let l = TextLayout(m), abs(l.size.width - m.box.width) < 0.05, abs(l.size.height - m.box.height) < 0.05 else { refused["text measured differently", default: 0] += 1; continue }
          m.replace(m.chars.count..<m.chars.count, with: " and quite a few more words than before", style: m.ids.last ?? 0); if let l = TextLayout(m) { m.box = l.size }
          around("before", n); steps.append(try act("text", n, [n]) { try scene.changeText(n) { try $0.write(n, m) } })
          around("text longer", n); t.check("text #\(n.index) is not cut off", (TextLayout(try scene.textModel(n.index))?.size.height ?? 0) <= (n.p.size?.height ?? 0) + 0.05 || n.p.flow?.autoSize ?? 0 == 0)
          steps.append(try act("text back", n, [n]) { try scene.changeText(n) { try $0.write(n, old) } }); around("text back", n); home("text", n)
        } else if k % 4 == 0, n.p.type != "TEXT", scene.canCopy(n), n.parent!.children.filter({ $0 === n }).count == 1 {
          let r = try scene.duplicate([n], by: .zero); steps.append(r.0); done["copy", default: 0] += 1; for q in r.1 { t.check("copy in order", q.parent.map { scene.arranges($0) } ?? false) }
          steps.append(try scene.delete(r.1)); home("copy", n)
        } else if k % 7 == 0, let q = n.parent, q.p.type != "INSTANCE", !q.fillsAny, let z = n.p.size, n.p.type != "TEXT", n.p.type != "INSTANCE", n.p.flow?.most == nil, n.p.flow?.least == nil {
          steps.append(try act("resize", n, [n, q]) { try scene.change([(n, [.resize(CGSize(width: z.width + 24, height: z.height + 11))])]) })
          steps.append(try act("resize back", n, [n, q]) { try scene.change([(n, [.resize(z)])]) }); if !n.hasChildren { home("resize", n) }
        } else {
          steps.append(try act("hide", n, [n]) { try scene.change([(n, [.visible(false)])]) })
          steps.append(try act("show", n, [n]) { try scene.change([(n, [.visible(true)])]) }); home("hide", n) }
      } catch let r as Refusal { refused[r.message, default: 0] += 1 }
      for s in steps.reversed() { _ = scene.revert(s) }
      t.check("nothing left behind", !doc.hasChanges)
    }
    // A few changes together, saved and opened again.
    for n in seated.shuffled(using: &rng).prefix(25) where !scene.isGone(n.index) { if let s = try? scene.change([(n, [.visible(false)])]) { keep.append(s) } }
    for n in seated.filter({ $0.p.type == "TEXT" }).shuffled(using: &rng).prefix(25) { var m = try scene.textModel(n.index); if m.hasLists || m.trims || !m.missingFonts.isEmpty { continue }
      m.replace(0..<0, with: "Longer words here ", style: m.ids.first ?? 0); if let l = TextLayout(m) { m.box = l.size }; keep.append(try scene.changeText(n) { try $0.write(n, m) }) }
    let end = h.signature(scene, page), aimed = Set(doc.edits.keys); try scene.export(from: zip, to: URL(fileURLWithPath: out))
    let d2 = try FigDocument(canvas: Archive(URL(fileURLWithPath: out)).read("canvas.fig")!), s2 = try Scene(d2), p2 = try s2.page(pg); t.check("reopened page is the same", h.agree(end, h.signature(s2, p2)))
    var moved = 0, odd = 0, tidied = 0; for i in doc.nodes.indices where d2.message[d2.nodes[i]] != doc.message[doc.nodes[i]] { moved += 1; if !aimed.contains(i) { if scene.onlyTidied(i, d2.message.subdata(in: d2.nodes[i])) { tidied += 1 } else { odd += 1 } } }
    t.check("only intended layers changed", odd == 0); print("records:", doc.nodes.count, "->", d2.nodes.count, "| changed:", moved, "of", aimed.count, "touched,", tidied, "copies let go of outdated letters")
    for s in keep.reversed() { _ = scene.revert(s) }; t.check("undoing everything gives the original bytes", !doc.hasChanges && doc.encodeMessage() == doc.message)
    for (k, v) in times.sorted(by: { $0.key < $1.key }) { let l = v.sorted { $0.0 < $1.0 }, w = l.last!; print(k, "x\(l.count)", String(format: "median %.2f ms, 95%% %.2f ms, slowest %.2f ms", l[l.count / 2].0, l[Int(Double(l.count) * 0.95)].0, w.0), "(depth \(w.1), #\(w.2))") }
    print("done:", done, "\nleft out:", refused, "\nsteps with text left as it was:", kept, "| layers rewritten though they look the same:", still)
    print(t.bad == 0 ? "PASS" : "FAIL", "checks passed:", t.ok, "failed:", t.bad)
  }
  func survey() throws {
    let names: Set<String> = ["type", "visible", "stackMode", "stackPadding", "stackJustify", "stackAlign", "stackCounterAlign", "stackWidth", "stackHeight", "stackPrimarySizing", "stackPrimaryAlignItems", "stackCounterAlignItems", "stackChildPrimaryGrow", "stackChildAlignSelf", "stackPositioning", "stackReverseZIndex",
      "stackWrap", "stackPercentChildrenShrink", "minSize", "maxSize", "stackCounterAlignContent", "stackLayoutVersion", "stackCounterSizing", "bordersTakeSpace", "horizontalConstraint", "verticalConstraint", "textAutoResize", "targetAspectRatio", "proportionsConstrained", "stackChildMarginTop", "stackChildMarginLeft", "stackSpacing"]
    var t: [String: Int] = [:]
    for i in 0..<scene.total() where scene.climb(i) != nil { let f = try scene.fields(i, names), k = f["type"] as? String ?? "?", stacked = (f["stackMode"] as? String ?? "NONE") != "NONE"
      for (n, v) in f where n != "type" { if n == "visible" { continue }
        let s: String = n.hasSuffix("Size") || n == "targetAspectRatio" || n.contains("Margin") || n == "stackSpacing" || n == "stackLayoutVersion" ? "" : "\(v)"; let kind = n.hasPrefix("stack") && !n.contains("Child") && n != "stackPositioning" ? (stacked ? "" : "(no layout) ") : k + " "
        t["\(n) \(kind)\(s)", default: 0] += 1 }
      if stacked { t["frames \(f["stackMode"]!) \(k)", default: 0] += 1; for n in ["stackPrimarySizing", "stackCounterSizing", "stackPrimaryAlignItems", "stackCounterAlignItems", "bordersTakeSpace"] where f[n] == nil { t["missing \(n)", default: 0] += 1 } } }
    for (k, v) in t.sorted(by: { $0.key < $1.key }) { print(v, k) }
  }

  /// Every layer on every page, without the contents of component copies. One page is held in memory at a time.
  func pages(hidden: Bool = true, _ f: (Node, Int) throws -> Void) throws {
    func go(_ n: Node, _ p: Int) throws { if !hidden, n.p.visible == false { return }; try f(n, p); if n.p.type != "INSTANCE" { for k in n.children { try go(k, p) } } }
    for p in scene.pages.indices { try autoreleasepool { scene.trim(); for i in try scene.emptyPage(p).1 { try autoreleasepool { try go(scene.layer(i), p) } } } } }
  /// Arranges every frame again and compares with where the file has things. Sizes of contents are the file's.
  func check(_ hidden: Bool) throws {
    var all = 0, ok = 0, fine = 0, why: [String: (Int, [String])] = [:], t = 0.0
    try pages(hidden: hidden) { n, _ in
      guard let m = n.p.stack, m != 0, n.p.type != "INSTANCE" else { return }
      all += 1; if m == 3 { why["grid", default: (0, [])].0 += 1; return }
      let t0 = Date(), bad = Solver.off(n); if Solver.off(n, 0.005) == nil { fine += 1 }; t += Date().timeIntervalSince(t0)
      guard let bad else { ok += 1; return }
      let f = n.p.flow, kids = n.children.filter { $0.p.visible != false && $0.p.absolute != true }
      let l = [bad, f?.wrap == true ? "wrap" : "", f?.alignCross == 3 ? "baseline" : "", kids.isEmpty ? "empty" : "", f?.borders == true && (n.p.strokes ?? []).contains(where: \.visible) ? "lines" : "", kids.contains { abs($0.p.transform?.b ?? 0) > 1e-6 } ? "turned" : "", f?.alignMain == 4 || f?.alignMain == 3 ? "between\(f!.alignMain!)" : "", f?.least != nil || f?.most != nil ? "limits" : "", kids.contains { $0.p.flow?.least != nil || $0.p.flow?.most != nil } ? "kid limits" : ""].filter { !$0.isEmpty }.joined(separator: " ")
      why[l, default: (0, [])].0 += 1; if why[l]!.1.count < 4 { why[l]!.1.append("\(n.index)") } }
    print(hidden ? "Hidden ones too:" : "Shown:", "frames \(all), same within 0.05: \(ok) (\(String(format: "%.3f", Double(ok) / Double(all) * 100))%), within 0.005: \(fine), \(String(format: "%.1f", t / Double(all) * 1e6)) us each")
    for (k, v) in why.sorted(by: { $0.value.0 > $1.value.0 }) { print(v.0, k, v.1) }
  }
}
private extension Node { var fillsAny: Bool { sizing(0) == .fill || sizing(1) == .fill } }
