import Foundation
import CoreGraphics

/// Changes layers inside component copies the way the app does, takes them back, exports, reopens and compares. For figtool.
public enum InstanceCheck {
  /// The file keeps numbers with fewer digits than they are worked out with. Less than a thousandth of a point apart is the same.
  private static let digits = try! NSRegularExpression(pattern: #"-?\d+\.\d+(e-?\d+)?"#)
  private static func same(_ x: [String], _ y: [String]) -> Bool {
    func near(_ p: String, _ q: String) -> Bool { let a = p as NSString, b = q as NSString, u = digits.matches(in: p, range: NSRange(location: 0, length: a.length)), v = digits.matches(in: q, range: NSRange(location: 0, length: b.length)); guard u.count == v.count else { return false }
      func bare(_ s: String, _ n: Int) -> String { digits.stringByReplacingMatches(in: s, range: NSRange(location: 0, length: n), withTemplate: "0") }
      return bare(p, a.length) == bare(q, b.length) && zip(u, v).allSatisfy { abs((Double(a.substring(with: $0.range)) ?? 0) - (Double(b.substring(with: $1.range)) ?? 1)) < 0.001 } }
    return x.count == y.count && zip(x, y).allSatisfy { $0 == $1 || near($0, $1) } }
  /// The first lines in which two looks differ, without the words of any text.
  private static func apart(_ x: [String], _ y: [String]) -> String {
    if x == y { return "" }; var out = " (\(x.count) and \(y.count) lines)"
    for (i, (p, q)) in zip(x, y).enumerated() where p != q { let k = zip(p, q).prefix { $0 == $1 }.count, cut = { (s: String) in String(s.dropFirst(max(0, k - 60)).prefix(150)) }; out += "\n    line \(i): \(cut(p))\n         and: \(cut(q))"; if out.count > 900 { break } }
    return out }
  public static func run(_ scene: Scene, _ zip: Archive, page n: Int, out: URL) throws -> Bool {
    setvbuf(stdout, nil, _IOLBF, 0); var bad = 0; func say(_ ok: Bool, _ s: String) { print(ok ? "pass" : "FAIL", s); if !ok { bad += 1 } }
    let page = try scene.page(n), painter = Painter(scene, zip); scene.shown = page; 
    func look(_ k: Node) -> String { let p = k.p; return "\(p.fills.map { "\($0.map { ($0.type, $0.color, $0.opacity, $0.visible) })" } ?? "-") \(p.strokes.map { "\($0.map { ($0.color, $0.opacity) })" } ?? "-") \(p.opacity ?? 1) \(p.visible ?? true) \(p.radii ?? []) \(p.strokeWeight ?? 0) \(p.text ?? "-") \(p.glyphs?.count ?? -1) \(p.glyphs?.first.map { "\($0)".suffix(60) } ?? "") \(p.size ?? .zero) \(p.transform ?? .identity) \(k.clips) \(p.effects?.count ?? -1) \(p.strokeAlign ?? 9) \(p.sided ?? false) \(p.sides ?? []) \(p.blend ?? -1) \(p.mask ?? false) \(p.smoothing ?? 0) \(p.factor ?? 1) \(p.background ?? []) \(p.dash ?? [])" }
    func whole(_ k: Node) -> [String] { [look(k)] + k.children.flatMap(whole) }
    func shot(_ k: Node) -> Data? { painter.picture(k, scale: 1)?.dataProvider?.data as Data? }
    var kinds: [String: Node] = [:], hosts: [Node] = [], seen = 0
    func walk(_ k: Node, _ deep: Int) { guard k.p.visible != false, seen < 60_000 else { return }; seen += 1
      if k.p.type == "INSTANCE", !k.insideInstance { hosts.append(k) }
      if k.insideInstance, (try? scene.spot(k)) != nil {
        let d = min((try? scene.spot(k).path.count) ?? 0, 4), type = k.p.type ?? "", tied = scene.linked(k, "TEXT_DATA") != nil
        if type == "TEXT", let t = k.p.text, !t.isEmpty, let m = try? scene.textModel(k), m.missingFonts.isEmpty, !m.hasLists, !m.trims { let q = "text \(tied ? "property" : "own") \(d)"; if kinds[q] == nil { kinds[q] = k } }
        else if Painter.boxes.contains(type), !(k.p.fills ?? []).isEmpty { let q = "\(type) \(d)\((k.outer?.p.factor ?? 1) != 1 ? " scaled" : "")"; if kinds[q] == nil { kinds[q] = k } }
        else if type == "VECTOR" { let q = "VECTOR \(d)"; if kinds[q] == nil { kinds[q] = k } } }
      for c in k.children { walk(c, deep + 1) } }
    for k in page.children { walk(k, 0) }
    print(hosts.count, "copies,", kinds.count, "kinds of layer inside them")
    // As in the window: layers in use stay the same objects, other copies are forgotten until drawn.
    let used = kinds.values.compactMap(\.outer); scene.held = { h in used.contains { $0 === h } }
    var want: [(id: String, look: String, what: String)] = [], touched = Set<Int>(), done: [Step] = []
    for (turn, (kind, k)) in kinds.sorted(by: { $0.key < $1.key }).enumerated() {
      // Other values each time: one copy can be part of a component that another one shows, and then it passes its changes on.
      let blue = CGFloat(turn + 1) / 100, faint = 0.4 + CGFloat(turn) / 100, round = 5 + CGFloat(turn) / 8, wide = 2 + CGFloat(turn) / 8
      guard let host = k.outer else { say(false, "\(kind): a layer in use was replaced"); continue }
      let id = scene.id(k), was = whole(host), bytes = scene.doc.bytes(host.index), clean = scene.doc.edits[host.index], path = try scene.spot(k).path
      func others(_ d: Data) throws -> [Data] { let f = try scene.fields("NodeChange", d); return try (scene.overrides(f) + scene.derived(f)).filter { $0.path != path && !(kind.contains("property") && $0.path == Array(path.dropLast())) }.map { try scene.withoutWorked($0.data, ["size", "transform"]) } }      // other words may well move what is beside them
      func attempt(_ what: String, _ ok: () -> Bool, _ f: () throws -> Step) throws {
        let a = whole(host); let s: Step; do { s = try f() } catch { say(false, "\(kind) \(what) \(id): \(error)"); return }
        let shown = ok(), now = whole(host), fresh = try whole(scene.layer(host.index)); say(shown && now != a, "\(kind): \(what) shows (\(id))"); if !shown { var up = "", q: Node? = k; while let x = q, x.insideInstance { up = " <\(x.p.type ?? "") \(scene.id(x)) in place \(x.parent?.children.contains { $0 === x } == true)" + up; q = x.parent }; let now = try scene.lookUp(scene.id(k))?.node ?? k
          print("   ", up, "\n    now", look(k), "\n    fresh", look(now), "\n    path", path.map(Scene.name), try scene.overrides(scene.own(host.index)).filter { $0.path.last == path.last }.map { try ($0.path.map(Scene.name), scene.parts("NodeChange", $0.data).map(\.name)) }) }
        if !shown, let m = try? scene.textModel(k) { print("   ", m.looks(nil).map { "\($0.fontName) \($0.size)" }, m.base.size, m.sharesStyle, k.p.text ?? "-", "\(try scene.changes(scene.fields("SymbolData", scene.own(host.index)["symbolData"] ?? Data([0]))["symbolOverrides"]).filter { $0.path == path }.map { try scene.parts("NodeChange", $0.data).map(\.name) })") }; if !Self.same(now, fresh) { say(false, "\(kind): \(what) differs from a fresh build" + Self.apart(now, fresh)) }
        let redo = scene.revert(s, zip); let undone = whole(host); say(Self.same(undone, a), "\(kind): undo of \(what)" + Self.apart(undone, a)); let again = scene.revert(redo, zip); say(Self.same(whole(host), now), "\(kind): redo of \(what)"); done.append(again) }
      if kind.hasPrefix("text") {
        try attempt("new words", { k.p.text == "Årgang 2 fi" && k.p.glyphs != nil }) { try scene.changeText(k) { s in var m = try s.textModel(k); m.replace(0..<m.chars.count, with: "Årgang 2 fi", style: m.ids.first ?? 0); try s.write(k, m) } }
        try attempt("bigger letters", { (try? scene.textModel(k))?.looks(nil).allSatisfy { $0.size == 31 } == true }) { try scene.changeText(k) { s in var m = try s.textModel(k); try s.restyle(&m, nil, .size(31)); try s.write(k, m) } }
      }
      try attempt("colour", { k.p.fills?.first { $0.type == 0 }?.color.prefix(3).elementsEqual([1, 0, blue]) { abs($0 - $1) < 0.001 } == true }) { try scene.change([(k, [.fill([1, 0, blue])])]) }
      try attempt("opacity", { abs((k.p.opacity ?? 1) - faint) < 0.001 }) { try scene.change([(k, [.opacity(faint)])]) }
      if !kind.hasPrefix("text"), !kind.hasPrefix("VECTOR") {
        try attempt("stroke", { !(k.p.strokes ?? []).isEmpty }) { try scene.change([(k, [.paint(.strokes, .add), .strokeWeight(wide)])]) }
        say(abs((k.p.strokeWeight ?? 0) - wide) < 0.01, "\(kind): stroke width is \(k.p.strokeWeight ?? -1)")
        if !kind.hasPrefix("ELL") { try attempt("corners", { k.p.radii?.allSatisfy { abs($0 - round) < 0.01 } == true }) { try scene.change([(k, [.radius(round)])]) } } }
      say(try others(bytes) == others(scene.doc.bytes(host.index)), "\(kind): the copy's other changes kept their bytes"); if try others(bytes) != others(scene.doc.bytes(host.index)) { let x = try others(bytes), y = try others(scene.doc.bytes(host.index)); print("    \(x.count) before, \(y.count) now;", try y.filter { !x.contains($0) }.prefix(3).map { "other: \(try scene.parts("NodeChange", $0).map(\.name))" }, try x.filter { !y.contains($0) }.prefix(3).map { "was: \(try scene.parts("NodeChange", $0).map(\.name))" }) }
      let list = scene.differences(k); say(!list.isEmpty, "\(kind): lists \(list.map(\.what).joined(separator: ", "))")
      // Taking everything back gives the component's own look.
      let r = try scene.reset(k, list), left = scene.differences(k); say(left.isEmpty, "\(kind): reset leaves \(left.map(\.what))"); _ = scene.revert(r, zip)
      if kind.contains("own 1") || kind.hasPrefix("FRAME 1") { try attempt("hiding", { k.p.visible == false }) { try scene.change([(k, [.visible(false)])]) } }
      want.append((id, look(k), kind)); touched.insert(host.index)
      var back: [Step] = []; for s in done.reversed() { back.append(scene.revert(s, zip)) }
      say(Self.same(whole(host), was) && scene.doc.edits[host.index] == clean, "\(kind): undoing it all gives back the same bytes"); for s in back.reversed() { _ = scene.revert(s, zip) }; done = [] }
    // Detaching must not change the picture.
    var same = 0, tried = 0, x0 = 15; for h in stride(from: 0, to: hosts.count, by: max(1, hosts.count / 40)).map({ hosts[$0] }) where !touched.contains(h.index) && h.parent != nil && h.p.size.map({ $0.width * $0.height < 4e6 }) == true {
      guard let before = shot(h) else { continue }; let a = try scene.layer(h.index); _ = whole(a); let p = h.parent!, kids = p.children.map(\.index)
      do { let (s, new) = try scene.detach([h]); tried += 1; if shot(new[0]) == before { same += 1 } else {
        // A plain frame holding the same things. Say which layer first looks different.
        func first(_ x: Node, _ y: Node, _ way: String) -> String? { if x !== a, look(x) != look(y) { return way + " " + (x.p.name ?? "") + "\n      " + look(x) + "\n      " + look(y) }; if x.children.count != y.children.count { return way + " \(x.p.name ?? "") children \(x.children.count) \(y.children.count)" }
          ; for (q, w) in Swift.zip(x.children, y.children) { if let r = first(q, w, way + "/" + (q.p.type ?? "")) { return r } }; return nil }
        if x0 > 0 { x0 -= 1; let q = shot(new[0]) ?? Data(), z = Swift.zip(before, q).map { abs(Int($0) - Int($1)) }; print("  differs: sizes \(before.count) \(q.count), \(z.filter { $0 > 0 }.count) bytes by up to \(z.max() ?? 0)", scene.id(h), h.p.name ?? "", first(a, new[0], "") ?? "nowhere: " + look(a) + "\n      " + look(new[0])) } }; _ = scene.revert(s, zip); if p.children.map(\.index) != kids || p.children.first(where: { $0 === h }).flatMap(shot) != before { say(false, "undo of detach \(scene.id(h))") } } catch let e as Refusal { print("  not detached:", e.message) } }
    say(same == tried && tried > 0, "\(same) of \(tried) detached copies look exactly the same")
    // A component on this page, or one used here, changes; its copies follow.
    var uses: [Int: [Node]] = [:]; for h in hosts where !touched.contains(h.index) { if let i = scene.component(of: h) { uses[i, default: []].append(h) } }
    let busy = uses.sorted { $0.value.count != $1.value.count ? $0.value.count > $1.value.count : $0.key < $1.key }.prefix(4); var mainLooks: [(String, String)] = []
    for (main, l) in busy { let m = try scene.layer(main); m.children.forEach { _ = $0 }
      let t = Date(), s = try scene.change([(m, [.fill([0, 0.5, 0.25])])]), ms = Date().timeIntervalSince(t) * 1000
      let plain = l.filter { h in !scene.differences(h).contains { $0.what == "Fill" && $0.layer == h.p.name } }
      say(plain.allSatisfy { $0.p.fills?.first { $0.type == 0 }?.color == [0, 0.5, 0.25, 1] }, "\(plain.count) of \(l.count) copies of #\(main) take its new colour, \(String(format: "%.1f", ms)) ms"); say(l.allSatisfy { h in (try? whole(scene.layer(h.index))) == whole(h) }, "#\(main): same as a fresh build")
      if let h = plain.first { mainLooks.append((scene.id(h), look(h))) }
      let u = scene.revert(s, zip); say(l.allSatisfy { h in (try? whole(scene.layer(h.index))) == whole(h) } && plain.allSatisfy { $0.p.fills?.first { $0.type == 0 }?.color != [0, 0.5, 0.25, 1] }, "#\(main): undo reaches the copies"); _ = scene.revert(u, zip)
      func text(_ k: Node) -> Node? { k.p.type == "TEXT" && !k.insideInstance && (try? scene.textModel(k).missingFonts.isEmpty) == true ? k : k.children.lazy.compactMap(text).first }
      if let x = text(m) { let old = x.p.text ?? "", t = Date(); _ = try scene.changeText(x) { s in var q = try s.textModel(x); q.replace(0..<q.chars.count, with: "Changed", style: q.ids.first ?? 0); try s.write(x, q) }; let ms = Date().timeIntervalSince(t) * 1000
        var hit = 0, of = 0; for h in l { func go(_ k: Node) { if k.index == x.index, k.outer === h { of += 1; if k.p.text == "Changed", k.p.glyphs?.count == 7 { hit += 1; if mainLooks.last?.0.hasPrefix("I") != true { mainLooks.append((scene.id(k), look(k))) } } else if k.p.text == old { say(false, "a copy still says the old words \(scene.id(k))") } }; k.children.forEach(go) }; go(h) }
        print("  #\(main) text: \(hit) of \(of) copies follow, the rest have their own words, \(String(format: "%.1f", ms)) ms") } }
    // Copying and deleting a component on the page.
    func find(_ k: Node) -> Node? { k.p.type == "SYMBOL" ? k : k.insideInstance ? nil : k.children.lazy.compactMap(find).first }
    if let m = page.children.lazy.compactMap(find).first { let l = uses[m.index] ?? []
      let (d, made) = try scene.duplicate([m], by: CGPoint(x: 10, y: 0)); 
      // Auto layout may give the copy another size, and then has to be in order itself.
      let kept = scene.seated(made[0]), at = { (k: Node) in String((kept ? look(k).replacingOccurrences(of: "\(k.p.size ?? .zero)", with: "size") : look(k)).prefix(60)) }
      say(made.first?.p.type == "INSTANCE" && scene.component(of: made[0]) == m.index && at(made[0]) == at(m) && (!kept || scene.arranges(made[0].parent!)), "duplicating a component gives a copy of it"); _ = scene.revert(d, zip)
      if let o = scene.obstacle(m) { do { _ = try scene.delete([m]); say(false, "deleted against the rules") } catch let e as Refusal { say(e.message == o.message, "a component placed by the frame around it is not deleted, with a message: \(o.message)") } } else { let before = l.first.flatMap(shot), s = try scene.delete([m]); say(l.first.flatMap(shot) == before && scene.mainPlace(m.index) == .deleted, "deleting a component leaves its \(l.count) copies as they were"); _ = scene.revert(s, zip); say(scene.mainPlace(m.index) == .page(m.index), "undo puts the component back") } } else { print("  no main component on this page") }
    // Out and in again.
    let mains = Set(scene.doc.edits.keys.filter { $0 < scene.doc.nodes.count && scene.kind($0) != "INSTANCE" }); try scene.export(from: zip, to: out)
    let z2 = try Archive(out), s2 = try Scene(FigDocument(canvas: z2.view("canvas.fig")!)); 
    // Words that several variants share reach all of them, so a look from before such a change is out of date. Only that excuses a difference.
    func says(_ k: Node) -> Bool { k.p.text == "Changed" }
    func held(_ k: Node) -> String { "\(k.p.type ?? "")" + (k.p.text.map { " \($0.count) letters\($0 == "Changed" ? " (the new words)" : "")" } ?? "") + (k.children.isEmpty ? "" : " [" + k.children.map(held).joined(separator: ", ") + "]") }
    func now(_ id: String, _ then: String) throws -> String { guard let n = try scene.lookUp(id)?.node, look(n) != then, says(n) else { return then }; return look(n) }
    for w in want { guard let f = try s2.lookUp(w.id) else { say(false, "\(w.what): lost"); continue }; let due = try scene.lookUp(w.id).map { look($0.node) } ?? now(w.id, w.look); say(look(f.node) == due, "\(w.what): the same after reopening"); if look(f.node) != due { print("   ", w.look, "\n   ", look(f.node), "\n    here now", try scene.lookUp(w.id).map { look($0.node) == look(f.node) ? "as reopened: a later change moved it" : look($0.node) } ?? "nothing") } }
    for var m in mainLooks { m.1 = try now(m.0, m.1); let f = try s2.lookUp(m.0); say(f.map { look($0.node) } == m.1, "copy \(m.0) of a changed component is the same after reopening"); if let f, look(f.node) != m.1 { print("   ", m.1, "\n   ", look(f.node), "\n    holds", try scene.lookUp(m.0).map { held($0.node) } ?? "", "\n    reopened", held(f.node)) } }
    // Later steps can change the same layers again, such as words that several variants share: what counts then is what the window shows in the end.
    for id in Set(want.map(\.id) + mainLooks.map(\.0)).sorted() { let live = try scene.lookUp(id)?.node, new = try s2.lookUp(id)?.node; say(live.map(look) == new.map(look), "\(id): reopened as it was in the end") }
    var other = 0, extra = 0; for i in 0..<scene.doc.nodes.count where scene.doc.message[scene.doc.nodes[i]] != s2.doc.message[s2.doc.nodes[i]] { if scene.doc.edits[i] == nil { extra += 1; if scene.kind(i) != "INSTANCE" { other += 1 } } }
    say(other == 0 && s2.heads.count == scene.doc.nodes.count, "\(touched.count) copies and \(mains.count) component layers changed; \(extra) other copies lost outdated letters or outlines, nothing else differs")
    print(bad == 0 ? "all passed" : "\(bad) failed"); return bad == 0
  }
}

extension Scene {
  /// Whether a record nobody touched differs only as it should: a copy that let go of what it had worked out from a component that changed.
  public func onlyTidied(_ i: Int, _ now: Data) -> Bool {
    guard kind(i) == "INSTANCE", doc.edits[i] == nil, var a = try? fields("NodeChange", doc.bytes(i)), var b = try? fields("NodeChange", now), let x = a.removeValue(forKey: "derivedSymbolData") else { return false }
    let y = b.removeValue(forKey: "derivedSymbolData"); return a == b && (y?.count ?? 0) < x.count }
}
