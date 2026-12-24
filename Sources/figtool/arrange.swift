import Foundation
import CoreGraphics
import ImageIO
import FigCodec

/// Checks for grouping, moving, copying and pasting layers.
struct Arranging {
  let zip: Archive, doc: FigDocument, scene: Scene
  init(_ z: Archive, _ d: FigDocument, _ s: Scene) { zip = z; doc = d; scene = s }
  func run(_ a: [String]) throws -> Bool {
    switch a[2] {
    case "arrangetest": try arrange(Int(a[3])!, a[4], a.count > 5 ? Int(a[5])! : 200, seconds: a.count > 5 ? .infinity : 60)
    case "pastetest": try paste(Int(a[3])!, a[4], a[5])
    default: return false }
    return true
  }
  final class Tally { var ok = 0, bad = 0
    func check(_ what: String, _ yes: Bool) { if yes { ok += 1 } else { bad += 1; if bad < 30 { print("FAIL:", what) } } } }
  func num(_ v: CGFloat) -> String { v.isFinite ? String(Int((v * 50).rounded())) : "nan" }
  /// Order, names, sizes and places of everything on a page.
  func signature(_ s: Scene, _ n: Node, deep: Int = 40) -> [String] {
    let t = n.toPage, z = n.p.size ?? .zero, h = s.heads[n.index]
    let nums: [CGFloat] = [t.a * 20, t.b * 20, t.c * 20, t.d * 20, t.tx, t.ty, z.width, z.height]
    let place = nums.map(num).joined(separator: ","), seen = n.p.visible ?? true, fade = n.p.opacity ?? 1
    var out = ["\(h.guid)|\(h.parent)|\(n.p.name ?? "")|\(n.p.type ?? "")|\(place)|\(n.p.type == "INSTANCE" ? -1 : n.children.count)|\(seen)|\(fade)"]
    if n.p.type != "INSTANCE", deep > 0 { for k in n.children { out += signature(s, k, deep: deep - 1) } }
    return out }
  /// Equal but for the last digit, since the file stores places with less precision than memory.
  func agree(_ a: [String], _ b: [String]) -> Bool { a.count == b.count && zip2(a, b).allSatisfy(alike) }
  func alike(_ x: String, _ y: String) -> Bool {
    if x == y { return true }; let p = x.split(separator: ",", omittingEmptySubsequences: false), q = y.split(separator: ",", omittingEmptySubsequences: false); guard p.count == q.count else { return false }
    return Swift.zip(p, q).allSatisfy { i, j in i == j || { guard let u = Double(i.split(separator: "|").last ?? ""), let v = Double(j.split(separator: "|").last ?? "") else { return false }; return abs(u - v) <= max(2, abs(u) * 1e-6) }() } }
  func all(_ n: Node) -> [Node] { [n] + (n.p.type == "INSTANCE" ? [] : n.children.flatMap(all)) }
  /// Whether two lists of rounded places agree to the last step of rounding.
  func same(_ a: CGAffineTransform, _ b: CGAffineTransform) -> Bool { [a.a - b.a, a.b - b.b, a.c - b.c, a.d - b.d].allSatisfy { abs($0) < 1e-4 } && abs(a.tx - b.tx) < 0.05 && abs(a.ty - b.ty) < 0.05 }

  func arrange(_ pg: Int, _ out: String, _ rounds: Int, seconds: Double) throws {
    let page = try scene.page(pg), t = Tally(); var rng = SystemRandomNumberGenerator()
    let everything = all(page); print("layers on page:", everything.count)
    let groups = everything.filter { $0.isGroup && ($0.p.size?.width.isFinite ?? false) }
    print("groups:", groups.count, "sized as Tern would:", groups.filter { scene.fits($0) }.count)
    // A group is stored with the same fields as groups made elsewhere, so ungrouping and grouping again gives the same box.
    let original = doc.edits
    for g in groups.prefix(200) where scene.obstacle(g) == nil && g.children.allSatisfy({ $0.p.mask != true }) && g.parent.map({ !$0.arranges }) ?? false && abs(g.p.transform?.b ?? 0) < 1e-6 && (g.p.transform?.a ?? 1) > 0 && (g.p.transform?.d ?? 1) > 0 {
      let was = (g.toPage, g.p.size!, g.children.map { ($0, $0.toPage) })
      let (s1, kids) = try scene.ungroup([g]); t.check("ungroup keeps places", zip2(kids, was.2).allSatisfy { $0 === $1.0 && same($0.toPage, $1.1) })
      let (s2, h) = try scene.group(kids, frame: false)
      t.check("group again gives the same box", same(h.toPage, was.0) && abs(h.p.size!.width - was.1.width) < 0.05 && abs(h.p.size!.height - was.1.height) < 0.05 && zip2(h.children, was.2).allSatisfy { $0 === $1.0 && same($0.toPage, $1.1) })
      _ = scene.revert(s2); _ = scene.revert(s1); t.check("undo ungroup", g.children.count == was.2.count && same(g.toPage, was.0))
    }
    t.check("undo leaves nothing behind", !doc.hasChanges && Set(original.keys).isSubset(of: doc.edits.keys)); print("group round trips: ok \(t.ok), failed \(t.bad)")

    // Random actions, each undone and done again.
    var refused: [String: Int] = [:], done: [String: Int] = [:], steps: [Step] = []
    let start = signature(scene, page)
    func act(_ name: String, _ f: () throws -> Step) {
      let before = signature(scene, page), bytes = doc.edits.filter { !$0.value.isEmpty }
      do {
        let s = try f(); let after = signature(scene, page); let back = scene.revert(s)
        t.check("undo \(name)", signature(scene, page) == before && doc.edits.filter { !$0.value.isEmpty } == bytes)
        let again = scene.revert(back); t.check("redo \(name)", signature(scene, page) == after); steps.append(again); done[name, default: 0] += 1
      } catch let r as Refusal { refused[r.message, default: 0] += 1; t.check("refusing \(name) changes nothing", signature(scene, page) == before && doc.edits.filter { !$0.value.isEmpty } == bytes) }
      catch { t.check("\(name): \(error)", false) }
    }
    // On a page with a hundred thousand layers 200 rounds take minutes. Asked for by number, they are all done.
    let from = Date(); for k in 0..<rounds {
      if -from.timeIntervalSinceNow > seconds { print("stopped after \(k) of \(rounds) rounds: \(Int(seconds)) seconds"); break }
      var live = Array(all(page).dropFirst()); if k % 4 != 0 { live = live.filter { $0.parent?.arranges == false } }; live = Array(live.shuffled(using: &rng).prefix(1000)); guard let first = live.randomElement(using: &rng) else { break }
      let near = first.parent!.children.shuffled(using: &rng).prefix(Int.random(in: 1...4, using: &rng)), pick = Int.random(in: 0...4, using: &rng) == 0 ? Array(live.shuffled(using: &rng).prefix(3)) : Array(near)
      let tops = scene.tops(pick), places = tops.map(\.toPage)
      // Frames with auto layout around a layer may move it, before or after the change.
      func led(_ n: Node) -> Bool { var k = n.parent; while let q = k { if q.arranges { return true }; k = q.parent }; return false }; let free = tops.map { !led($0) }
      func still(_ what: String) { t.check("\(what) keeps places on the page", zip2(tops, Array(zip2(places, free))).allSatisfy { n, v in n.parent == nil || !v.1 || led(n) || same(n.toPage, v.0) }) }
      switch Int.random(in: 0...9, using: &rng) {
      case 0: act("move") { try scene.change(tops.map { n in (n, [.move(CGPoint(x: (n.p.transform?.tx ?? 0) + 13, y: (n.p.transform?.ty ?? 0) - 7))]) }) }
      case 1: act("fade") { try scene.change(tops.map { ($0, [.opacity(0.5), .rename("Renamed")]) }) }
      case 2: act("duplicate") { try scene.duplicate(pick, by: CGPoint(x: 9, y: 9)).0 }
      case 3: act("delete") { try scene.delete(pick) }
      case 4: act("reorder") { try scene.reorder(pick, up: .random(using: &rng), all: .random(using: &rng)) }; still("reorder")
      case 5: act("group") { try scene.group(pick, frame: false).0 }; still("group")
      case 6: act("frame") { try scene.group(pick, frame: true).0 }; still("frame")
      case 7: act("ungroup") { try scene.ungroup(pick).0 }
      case 8: let to = live.filter { scene.holds($0) }.randomElement(using: &rng) ?? page; act("change parent") { try scene.move(pick, into: to, at: Int.random(in: 0...to.children.count, using: &rng)) }; still("change parent")
      default: act("copy and paste") { let c = try scene.copied(pick); return try scene.paste(c, into: page, above: nil) { $0 }.0 } }
    }
    print("done:", done, "\nrefused:", refused)
    let end = signature(scene, page), touched = Set(doc.edits.keys)
    try scene.export(from: zip, to: URL(fileURLWithPath: out))
    let d2 = try FigDocument(canvas: Archive(URL(fileURLWithPath: out)).read("canvas.fig")!), s2 = try Scene(d2), p2 = try s2.page(pg), again = signature(s2, p2)
    t.check("reopened page is the same: \(end.count) and \(again.count) layers", agree(end, again))
    if end != again { for (x, y) in zip2(end, again) where !alike(x, y) { print("  in Tern ", x, "\n  reopened", y); break } }
    var k = 0, moved = 0, shown = 0; for i in doc.nodes.indices { if doc.edits[i]?.isEmpty == true { continue }; if d2.message[d2.nodes[k]] != doc.message[doc.nodes[i]] { moved += 1; if !touched.contains(i), shown < 5 { shown += 1; print("  not meant to change:", i) } }; k += 1 }
    t.check("only intended layers changed", moved <= touched.count && shown == 0); print("records:", doc.nodes.count, "->", d2.nodes.count, "| changed:", moved, "of", touched.count, "touched")
    for s in steps.reversed() { _ = scene.revert(s) }
    t.check("undoing everything gives the original page", signature(scene, page) == start && !doc.hasChanges)
    t.check("undoing everything exports the original bytes", doc.encodeMessage() == doc.message)
    print(t.bad == 0 ? "PASS" : "FAIL", "checks passed:", t.ok, "failed:", t.bad)
  }
  func zip2<A, B>(_ a: [A], _ b: [B]) -> Zip2Sequence<[A], [B]> { Swift.zip(a, b) }

  /// How different two pictures are, from 0 to 1, and the share of pixels that clearly differ.
  func difference(_ a: CGImage?, _ b: CGImage?) -> (Double, Double)? {
    guard let a, let b, a.width == b.width, a.height == b.height, let x = a.dataProvider?.data as Data?, let y = b.dataProvider?.data as Data?, x.count == y.count else { return nil }
    var sum = 0, far = 0; for i in 0..<x.count { let d = abs(Int(x[i]) - Int(y[i])); sum += d; if d > 40 { far += 1 } }; return (Double(sum) / Double(x.count) / 255, Double(far) / Double(x.count)) }
  /// Draws one layer with its pictures.
  func shot(_ p: Painter, _ n: Node, _ k: CGFloat) -> CGImage? { let r = CGRect(origin: .zero, size: n.p.size ?? .zero).applying(n.p.transform ?? .identity); return p.render(n, r, scale: k) }
  func paste(_ pg: Int, _ out: String, _ other: String) throws {
    let z2 = try Archive(URL(fileURLWithPath: other)), d2 = try FigDocument(canvas: z2.view("canvas.fig")!), s2 = try Scene(d2), p2 = try s2.page(0), t = Tally()
    let page = try scene.page(pg), from = Painter(scene, zip), to = Painter(s2, z2), before = signature(s2, p2)
    func screens(_ n: Node) -> [Node] { n.children.flatMap { $0.p.type == "SECTION" ? screens($0) : [$0] } }
    var made: [(Node, CGImage?)] = [], steps: [Step] = []
    var saved = 0
    let picks = screens(page).filter { !$0.insideInstance && $0.p.visible != false && (try? scene.copyable([$0])) != nil && min($0.p.size?.width ?? 0, $0.p.size?.height ?? 0) > 8 }.prefix(12)
    for n in picks {
      let k = min(1, 700 / max(n.p.size!.width, n.p.size!.height)), was = shot(from, n, k), t0 = Date()
      let parcel = try scene.parcel(scene.copied([n]), zip), t1 = Date()
      do {
        let (s, new) = try s2.paste(parcel, into: p2, above: nil, z2) { $0.concatenating(CGAffineTransform(translationX: 5000, y: 0)) }; steps.append(s)
        let now = shot(to, new[0], k), d = difference(was, now)
        t.check("looks the same: \(n.p.name ?? "") \(d.map { "\($0)" } ?? "sizes differ")", d.map { $0.0 < 0.004 } ?? false); made.append((new[0], now))
        if let d, d.0 >= 0.004, let dir = ProcessInfo.processInfo.environment["FIG_DIFF"], let was, let now { save(was, "\(dir)/paste-\(made.count)-was.png"); save(now, "\(dir)/paste-\(made.count)-now.png") }   // both, to compare by eye
        if saved < 2, let now, let q = CGImageDestinationCreateWithURL(URL(fileURLWithPath: out + "_\(saved).png") as CFURL, "public.png" as CFString, 1, nil) { saved += 1; CGImageDestinationAddImage(q, now, nil); CGImageDestinationFinalize(q) }
        print(String(format: "%.0f ms packing, %.0f ms pasting", t1.timeIntervalSince(t0) * 1000, Date().timeIntervalSince(t1) * 1000), "| records", s.count, "components", parcel.componentCount, "images", parcel.images.count, "| difference", d.map { String(format: "%.5f, %.4f of pixels", $0.0, $0.1) } ?? "-", "|", n.p.type ?? "", n.p.size!)
      } catch let r as Refusal { print("refused:", r.message) }
    }
    try s2.export(from: z2, to: URL(fileURLWithPath: out))
    let z3 = try Archive(URL(fileURLWithPath: out)), d3 = try FigDocument(canvas: z3.read("canvas.fig")!), s3 = try Scene(d3), p3 = try s3.page(0), again = Painter(s3, z3)
    let end = signature(s2, p2), reopened = signature(s3, p3); t.check("reopened page is the same", agree(end, reopened))
    for (n, im) in made { let k = min(1, 700 / max(n.p.size!.width, n.p.size!.height)), g = s2.heads[n.index].guid, m = p3.children.first { s3.heads[$0.index].guid == g }
      let back = m.flatMap { shot(again, $0, k) }, d = difference(im, back)
      if let d, d.0 >= 0.0002, let dir = ProcessInfo.processInfo.environment["FIG_DIFF"], let im, let back { save(im, "\(dir)/reopen-was.png"); save(back, "\(dir)/reopen-now.png")
        if let src = picks.first(where: { $0.p.name == n.p.name }), let o = shot(from, src, k) { print("  original/pasted", difference(o, im) as Any, "original/reopened", difference(o, back) as Any); save(o, "\(dir)/reopen-orig.png") }
        if let f = shot(Painter(s2, z2), n, k) { print("  pasted, drawn afresh/pasted", difference(f, im) as Any, "afresh/reopened", difference(f, back) as Any) }
        if let q = try? s2.page(0).children.first(where: { $0.index == n.index }), let f = shot(Painter(s2, z2), q, k) { print("  pasted, read afresh/pasted", difference(f, im) as Any, "/reopened", difference(f, back) as Any) }
      }
      t.check("looks the same after reopening \(n.p.name ?? "") \(d.map { "\($0)" } ?? "")", (d?.0 ?? 1) < 0.0002) }
    t.check("layers already in the file are unchanged", d2.nodes.indices.allSatisfy { d3.message[d3.nodes[$0]] == d2.message[d2.nodes[$0]] })
    t.check("outlines already in the file are unchanged", d2.blobs.indices.allSatisfy { d3.message[d3.blobs[$0]] == d2.message[d2.blobs[$0]] })
    t.check("pages are the same", s3.pages.count == s2.pages.count)
    print("records:", d2.nodes.count, "->", d3.nodes.count, "| outlines:", d2.blobs.count, "->", d3.blobs.count, "| images:", z2.entries.count, "->", z3.entries.count)
    for s in steps.reversed() { _ = s2.revert(s, z2) }
    t.check("undo gives the original file", signature(s2, p2) == before && !d2.hasChanges && z2.added.isEmpty && d2.encodeMessage() == d2.message)
    print(t.bad == 0 ? "PASS" : "FAIL", "checks passed:", t.ok, "failed:", t.bad)
  }
}
