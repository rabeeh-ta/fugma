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
    case "layoutshow": for i in a[3...] { print(Solver.show(try scene.layer(Int(i)!))) }
    case "layoutslow": let page = try scene.page(Int(a[4])!); defer { withExtendedLifetime(page) {} }; guard let n = Arranging(zip, doc, scene).all(page).first(where: { $0.index == Int(a[3])! }) else { print("not on that page"); return true }; for _ in 0..<(a.count > 5 ? Int(a[5])! : 8) { let t = Date(), s = try scene.change([(n, [.visible(false)])]); print("hide", ms(t), "layers", s.count, s.changed.count); let u = Date(); _ = scene.revert(s); print("back", ms(u)) }
      let u = n.parent!; print(Solver.show(u).prefix(3000)); let t = Date(); _ = scene.arranges(u); print("judge", ms(t))
    case "layouttest": try edits(Int(a[3])!, a[4], a.count > 5 ? Int(a[5])! : 200)
    default: return false }
    return true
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
      guard let n = (k % 3 == 0 ? seated.filter { $0.p.type == "TEXT" } : k % 5 == 0 ? seated.filter { $0.hasChildren && $0.p.type != "INSTANCE" } : seated).randomElement(using: &rng) else { continue }
      screen = n; while let q = screen.parent, q !== page { screen = q; if q.parent?.p.type == "SECTION" { break } }; start = h.signature(scene, screen)
      var steps: [Step] = []
      do {
        if n.p.type == "TEXT", k % 2 == 0 {
          var m = try scene.textModel(n.index); let old = m; if m.hasLists || m.trims || !m.missingFonts.isEmpty { refused["text Tern can't lay out", default: 0] += 1; continue }
          guard let l = TextLayout(m), abs(l.size.width - m.box.width) < 0.05, abs(l.size.height - m.box.height) < 0.05 else { refused["text measured differently", default: 0] += 1; continue }
          m.replace(m.chars.count..<m.chars.count, with: " and quite a few more words than before", style: m.ids.last ?? 0); if let l = TextLayout(m) { m.box = l.size }
          steps.append(try act("text", n, [n]) { try scene.changeText(n) { try $0.write(n, m) } })
          t.check("text #\(n.index) is not cut off", (TextLayout(try scene.textModel(n.index))?.size.height ?? 0) <= (n.p.size?.height ?? 0) + 0.05 || n.p.flow?.autoSize ?? 0 == 0)
          steps.append(try act("text back", n, [n]) { try scene.changeText(n) { try $0.write(n, old) } }); home("text", n)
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
    var moved = 0, odd = 0; for i in doc.nodes.indices where d2.message[d2.nodes[i]] != doc.message[doc.nodes[i]] { moved += 1; if !aimed.contains(i) { odd += 1 } }
    t.check("only intended layers changed", odd == 0); print("records:", doc.nodes.count, "->", d2.nodes.count, "| changed:", moved, "of", aimed.count, "touched")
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
