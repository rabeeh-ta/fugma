import Foundation
import CoreGraphics

/// Tries every change of paints, lines, effects and shapes on layers of a real design: plain ones, ones with a shared style, in copies, in copies in copies, in scaled copies, mirrored, turned, 0 wide.
/// After each change, what shows must be what the file says, the canvas must have painted everything that looks different, and undoing must leave all as it was. Tells kinds and numbers only, nothing of the design.
public enum RealCheck {
  private static func r(_ v: CGFloat?) -> String { guard let v else { return "-" }; let x = (v * 50).rounded() / 50; return "\(x == 0 ? 0 : x)" }
  private static func r(_ z: CGSize?) -> String { r(z?.width) + "x" + r(z?.height) }
  private static func r(_ t: CGAffineTransform?) -> String { guard let t else { return "-" }; return [t.a, t.b, t.c, t.d].map { r($0) }.joined(separator: ",") + "," + r(t.tx) + "," + r(t.ty) }
  private static func paint(_ p: Paint) -> String { "[\(p.type) \(r(p.opacity)) \(p.visible) \(p.blend) \(p.color.map { r($0) }) \(p.stops.map { "\($0.0.map { r($0) })@" + r($0.1) }) \(p.type == 0 ? "" : r(p.transform)) \(p.image?.prefix(6) ?? "") \(p.scaleMode) \(p.colorVar.map(String.init) ?? "")]" }
  /// A layer in words: its own values, each under a name.
  static func own(_ s: Scene, _ n: Node) -> [(String, String)] {
    let p = n.p, box = Painter.boxes.contains(p.type ?? ""); let k = CGAffineTransform(scaleX: p.geoScale ?? 1, y: p.geoScale ?? 1); func four(_ b: CGRect) -> String { let l: [CGFloat] = [b.minX, b.minY, b.width, b.height]; return l.map { (v: CGFloat) -> String in r(v) }.joined(separator: " ") }
    func one(_ g: PathRef) -> String { guard let o: CGPath = s.outline(g.blob) else { return "\(g.style) lost" }; let b: String = o.isEmpty ? "none" : four(o.boundingBoxOfPath.applying(k)); return "\(g.style) \(b)" }
    func geo(_ l: [PathRef]?) -> String { (l ?? []).map(one).joined(separator: "|") }
    return [("type", p.type ?? "-"), ("name", p.name ?? "-"), ("shown", "\(p.visible != false)"), ("opacity", r(p.opacity ?? 1)), ("blend", "\(p.blend ?? 0)"), ("size", r(p.size)), ("place", r(p.transform)), ("fills", p.allFills.map(paint).joined()), ("strokes", (p.strokes ?? []).map(paint).joined()),
      ("effects", (p.effects ?? []).map { "[\($0.type) \($0.visible) \(r($0.offset.x)),\(r($0.offset.y)) \(r($0.radius)) \(r($0.spread)) \($0.blend) \($0.behind) \($0.color.map { r($0) })]" }.joined()), ("fill style", "\(p.fillStyle.map { $0 == Scene.noStyle ? 0 : $0 } ?? 0)"), ("stroke style", "\(p.strokeStyle.map { $0 == Scene.noStyle ? 0 : $0 } ?? 0)"), ("corners", (p.radii ?? [0, 0, 0, 0]).map { r($0) }.joined(separator: " ")), ("smoothing", r(CGFloat(p.smoothing ?? 0))),
      ("weight", r(p.strokeWeight ?? 1)), ("side", "\(p.strokeSide ?? 1)"), ("cap", "\(p.strokeCap ?? 0)"), ("join", "\(p.strokeJoin ?? 0)"), ("miter", r(p.miter ?? 4)), ("dash", (p.dash ?? []).map { r($0) }.joined(separator: " ")), ("sides", n.strokeSides.map { r($0) }.joined(separator: " ")), ("layout", "\(p.stack ?? 0) " + r(p.gap ?? 0)),
      ("words", p.text ?? ""), ("letters", (p.glyphs ?? []).isEmpty ? "" : "\(p.glyphs!.count) " + r(p.glyphs!.last!.position.x) + " " + r(p.glyphs!.last!.position.y) + " " + r(p.glyphs!.last!.size)), ("area", box ? "" : geo(p.fillGeo)), ("line", box ? "" : geo(p.strokeGeo)), ("brush", "\(p.rough != nil)"), ("inside", "\(n.children.count)")] }
  static func all(_ s: Scene, _ n: Node) -> [[(String, String)]] { [own(s, n)] + n.children.flatMap { all(s, $0) } }
  /// The same but for what gets lost in rounding.
  private static func near(_ a: String, _ b: String) -> Bool {
    let mark = CharacterSet(charactersIn: " ,|[]x@"), x = a.components(separatedBy: mark), y = b.components(separatedBy: mark); return x.count == y.count && zip(x, y).allSatisfy { p, q in p == q || (Double(p).flatMap { u in Double(q).map { abs(u - $0) < 0.05 } } ?? false) } }
  static func differ(_ a: [[(String, String)]], _ b: [[(String, String)]]) -> [String] {
    if a.count != b.count { return ["layers \(a.count) and \(b.count)"] }; var o: [String] = []
    for (i, (x, y)) in zip(a, b).enumerated() { for (p, q) in zip(x, y) where p.1 != q.1 && !near(p.1, q.1) { let secret = ["name", "words"].contains(p.0); o.append("\(p.0) of \(x[0].1)\(i == 0 ? "" : " in it"): " + (secret ? "differs" : "\(p.1.prefix(90)) shown, \(q.1.prefix(90)) in the file")) } }
    return Array(o.prefix(3)) }

  struct Op { let name: String, fits: (Node) -> Bool, run: (Node) throws -> Step }
  static func ops(_ s: Scene) -> [Op] {
    func e(_ name: String, _ fits: @escaping (Node) -> Bool = { _ in true }, _ l: @escaping (Node) -> [Edit]) -> Op { Op(name: name, fits: fits) { n in try s.change([(n, l(n))]) } }
    let red: [CGFloat] = [1, 0, 0, 1], word: (Node) -> Bool = { $0.isWords }, line: (Node) -> Bool = { $0.p.strokes?.isEmpty == false }, full: (Node) -> Bool = { $0.p.fills?.isEmpty == false }, fx: (Node) -> Bool = { $0.p.effects?.isEmpty == false }, form: (Node) -> Bool = { !$0.hasChildren && !$0.isWords && $0.p.type != "INSTANCE" }; _ = word
    var l = [e("fill") { _ in [.fill([0, 0, 1, 1])] }, e("fill added") { _ in [.paint(.fills, .add)] }, e("fill color", full) { _ in [.paint(.fills, .color(0, red))] }, e("fill opacity", full) { _ in [.paint(.fills, .opacity(0, 0.4))] }, e("fill hidden", full) { _ in [.paint(.fills, .visible(0, false))] }, e("fill removed", full) { _ in [.paint(.fills, .remove(0))] },
      e("fill blend", full) { _ in [.paint(.fills, .blend(0, 4))] }, e("fill moved") { _ in [.paint(.fills, .add), .paint(.fills, .move([0], 2))] }, e("stroke added") { _ in [.paint(.strokes, .add)] }, e("stroke color", line) { _ in [.paint(.strokes, .color(0, red))] }, e("stroke removed", line) { _ in [.paint(.strokes, .remove(0))] },
      e("weight", line) { n in [.strokeWeight((n.p.strokeWeight ?? 1) + 3)] }, e("stroke inside", line) { _ in [.look(.side(1))] }, e("stroke outside", line) { _ in [.look(.side(2))] }, e("stroke center", line) { _ in [.look(.side(0))] }, e("dashes", line) { _ in [.look(.dash([6, 3]))] }, e("dash cap", line) { _ in [.look(.dash([6, 3])), .shape(.dashCap(1))] },
      e("cap", line) { _ in [.shape(.cap(1))] }, e("join", line) { _ in [.shape(.join(2))] }, e("miter", line) { _ in [.shape(.miter(1.2))] }, e("one side", { $0.isBox && line($0) }) { _ in [.look(.sides([5, nil, nil, nil]))] }, e("brushed line", line) { _ in [.shape(.rough(.drawn((frequency: 0.5, wiggle: 3, smoothen: 0.5))))] }, e("width profile", line) { _ in [.shape(.rough(.widths(Rough.shapes[1].stops)))] },
      e("opacity") { _ in [.opacity(0.3)] }, e("blend") { _ in [.look(.blend(4))] }, e("corners", { $0.isBox || $0.isShape }) { _ in [.radius(7)] }, e("one corner", { $0.isBox }) { _ in [.look(.corners([9, nil, nil, nil]))] }, e("smoothing", { $0.isBox }) { _ in [.radius(9), .look(.smoothing(0.6))] },
      e("resized") { n in let z = n.p.size ?? .zero; return [.resize(CGSize(width: z.width * 1.25 + 4, height: z.height * 1.5 + 3))] }, e("moved") { n in [.move(CGPoint(x: (n.p.transform?.tx ?? 0) + 11, y: (n.p.transform?.ty ?? 0) + 5))] }, e("hidden") { _ in [.visible(false)] },
      e("effect color", { ($0.p.effects?.first?.type ?? 9) < 2 }) { _ in [.effect(.color(0, red))] }, e("effect radius", fx) { _ in [.effect(.radius(0, 9))] }, e("effect hidden", fx) { _ in [.effect(.visible(0, false))] }, e("effect removed", fx) { _ in [.effect(.remove(0))] }, e("effect blend", { ($0.p.effects?.first?.type ?? 9) < 2 }) { _ in [.effect(.blend(0, 4))] }, e("effects cleared", fx) { _ in [.effect(.clear)] }, e("solid line", { ($0.p.dash ?? []).isEmpty == false }) { _ in [.look(.dash([]))] }, e("strokes cleared", line) { n in (n.p.strokes ?? []).map { _ in .paint(.strokes, .remove(0)) } }, e("fills cleared", full) { n in (n.p.fills ?? []).map { _ in .paint(.fills, .remove(0)) } }, Op(name: "clip", fits: { ["FRAME", "SYMBOL"].contains($0.p.type ?? "") && !$0.insideInstance && !$0.isGroup }) { n in try s.recorded { _ = try s.step { _ in try s.setClip(n, n.p.noClip == true) } } },
      e("padding", { $0.lane != nil }) { _ in [.flow(.pads([5, 6, 7, 8]))] }, e("gap", { $0.lane != nil }) { _ in [.flow(.gap(13))] }, e("aligned", { $0.lane != nil }) { _ in [.flow(.align(main: 2, cross: 1))] }]
    // Shared styles and variables of the file, and what is done to pictures
    let color = s.sharedStyles(.fill), look = s.sharedStyles(.effect), hue = s.modes.choices([.color], at: nil).first?.id, size = s.modes.choices([.number], at: nil).first?.id, pic: (Node) -> Bool = { $0.p.fills?.first?.type == 5 }
    for (k, w) in [(color.first, "a style"), (color.first { !$0.isOwn }, "a style of a library")] { if let k { l.append(Op(name: "fill: \(w)", fits: { _ in true }) { try s.wear([$0], .fill, k) }); l.append(Op(name: "stroke: \(w)", fits: line) { try s.wear([$0], .stroke, k) }) } }
    if let k = look.first { l.append(Op(name: "effect: a style", fits: { _ in true }) { try s.wear([$0], .effect, k) }) }
    l += [Op(name: "fill style left", fits: { $0.p.fillStyle != nil }) { try s.leave([$0], .fill) }, Op(name: "stroke style left", fits: { $0.p.strokeStyle != nil }) { try s.leave([$0], .stroke) }, Op(name: "effect style left", fits: fx) { try s.leave([$0], .effect) }]
    if let hue { l += [e("fill: a variable", full) { _ in [.paint(.fills, .follow(0, hue))] }, e("stroke: a variable", line) { _ in [.paint(.strokes, .follow(0, hue))] }, e("shadow: a variable", { ($0.p.effects?.first?.type ?? 9) < 2 }) { _ in [.effect(.follow(0, hue))] }] }
    if let size { l.append(e("blur: a variable", { ($0.p.effects?.first?.type ?? 9) < 2 }) { _ in [.effect(.bind(0, .blur, size))] }) }
    l += [e("fill: no variable", { $0.p.fills?.first?.colorVar != nil }) { _ in [.paint(.fills, .follow(0, nil))] }, e("stroke: no variable", { $0.p.strokes?.first?.colorVar != nil }) { _ in [.paint(.strokes, .follow(0, nil))] }]
    for (m, w) in ["cropped", "fitted", "filled", "tiled"].enumerated() { l.append(e("picture \(w)", pic) { _ in [.look(.picture(.fills, 0, .mode(m)))] }) }
    l += [e("picture turned", pic) { _ in [.look(.picture(.fills, 0, .turn))] }, e("picture adjusted", pic) { _ in [.look(.picture(.fills, 0, .adjust(4, 0.4)))] }]
    for (t, w) in ["", "linear", "radial", "angular", "diamond"].enumerated().dropFirst() { l.append(e("\(w) fill") { _ in [.paint(.fills, .add), .paint(.fills, .kind(0, t)), .paint(.fills, .stops(0, [(red, 0.1), ([0, 1, 0, 0.5], 0.9)]))] }) }
    for t in EffectChange.order { l.append(e("\((EffectChange.names[t] ?? "").lowercased()) added") { _ in [.effect(.add(t))] }) }
    for c in [LineCap.arrow, .reverse, .round] { l.append(e("end: \(c.title.lowercased())", { ["LINE", "VECTOR"].contains($0.p.type ?? "") && line($0) }) { _ in [.line(.caps(start: c.rawValue, end: c.rawValue))] }) }
    l += [Op(name: "flattened", fits: { $0.isLoose }) { try s.flatten([$0]).0 }, Op(name: "outlined", fits: { $0.isLoose && (line($0) || $0.isWords) }) { try s.outlineStroke([$0]).0 }, Op(name: "simplified", fits: { $0.p.type == "VECTOR" }) { try s.remake($0, .simplify(1)).0 }, Op(name: "offset", fits: { $0.p.type == "VECTOR" }) { try s.remake($0, .offset(3, round: true)).0 }, Op(name: "split", fits: { $0.p.type == "VECTOR" && $0.isLoose }) { try s.split([$0]).0 },
      Op(name: "cut", fits: { form($0) && $0.isLoose }) { n in let f = n.pageFrame; return try s.cut(n, from: CGPoint(x: f.minX - 5, y: f.minY - 7), to: CGPoint(x: f.maxX + 6, y: f.maxY + 4))?.step ?? Step() }, Op(name: "erased", fits: { form($0) && $0.isLoose }) { n in let f = n.pageFrame; return try s.erase([n], along: [CGPoint(x: f.minX - 3, y: f.midY), CGPoint(x: f.midX, y: f.midY + 1)], Eraser())?.0 ?? Step() },
      Op(name: "points set", fits: { form($0) && $0.isLoose }) { n in try s.setPoints(n, Settled(try s.points(of: n))).0 }, Op(name: "united with a box", fits: { form($0) && $0.isLoose }) { n in let f = CGRect(origin: CGPoint(x: n.p.transform?.tx ?? 0, y: n.p.transform?.ty ?? 0), size: CGSize(width: 20, height: 20)); return try s.recorded { let b = try s.create("ROUNDED_RECTANGLE", name: "Box", in: n.parent!, frame: f); _ = try s.combine([n, b], .union) } },
      Op(name: "duplicated", fits: { $0.isLoose }) { try s.duplicate([$0], by: CGPoint(x: 13, y: 9)).0 }, Op(name: "scaled", fits: { $0.isLoose }) { try s.scale([$0], by: 1.5, about: .zero).0 }, Op(name: "used as a mask", fits: { $0.isLoose }) { try s.useAsMask([$0]).0 }]
    return l }

  /// What makes a layer a case of its own.
  static func kinds(_ s: Scene, _ n: Node) -> [String] {
    let p = n.p, t = n.toPage, z = p.size ?? .zero; var k: [String] = []; var deep = 0, up: Node? = n.insideInstance ? n.nearest : nil; while let c = up { deep += 1; up = c.insideInstance ? c.nearest : nil }
    if deep == 1 { k.append("in a copy") } else if deep > 1 { k.append("in a copy in a copy") }; if n.inScaledSlot || n.ancestorScaled { k.append("scaled copy") }
    if p.fillStyle != nil || p.strokeStyle != nil { k.append("paint style") }; if (try? s.own(n.index)["styleIdForEffect"]) ?? nil != nil { k.append("effect style") }
    if t.a * t.d - t.b * t.c < 0 { k.append("mirrored") } else if abs(t.b) > 1e-4 { k.append("turned") }; if z.width < 0.01 || z.height < 0.01 { k.append("0 wide") }; if n.parent?.isGroup == true { k.append("in a group") }; if n.parent?.isCombined == true { k.append("in a combined shape") }; if n.isWords, p.styleTable?.isEmpty == false { k.append("mixed text") }
    if (p.fills ?? []).contains(where: { $0.colorVar != nil }) { k.append("color variable") }; if p.mask == true { k.append("mask") }; if n.parent?.arranges == true { k.append("in auto layout") }
    return k.isEmpty ? ["plain"] : k }

  /// What an instance, its component and its own changes say about paint, as it stands in the file.
  private static func raw(_ s: Scene, _ n: Node) {
    func told(_ f: [String: Data]) -> String {
      var o: [String] = []
      for k in ["styleIdForFill", "styleIdForStrokeFill"] { guard let d = f[k] else { continue }; let g: GUID?? = try? s.read(d) { try s.style(&$0) }; o.append("\(k) " + ((g ?? nil).map { String($0) } ?? "lost")) }
      for k in ["fillPaints", "strokePaints"] { guard let d = f[k], let l = try? s.items("Paint", d) else { continue }; var w = ""; for x in l { if let q = try? s.read(x, { try s.paint(&$0) }) { w += paint(q) } }; o.append(k + " " + w) }
      return o.isEmpty ? "nothing" : o.joined(separator: ", ") }
    let f = (try? s.own(n.index)) ?? [:]; print("   record:", told(f)); guard let m = s.component(of: n) else { return }; print("   component:", told((try? s.own(m)) ?? [:])); let me = (try? s.selves(m)) ?? []
    for e in (try? s.overrides(f)) ?? [] where me.contains(e.path) { print("   itself:", told((try? s.fields("NodeChange", e.data)) ?? [:])) } }

  /// Layers of a real design, some of every type in every case, one after the other.
  public static func each(_ u: URL, _ count: Int, most: Int, _ f: (Engine, Node, String) throws -> Void) throws {
    let g = try Engine(u), s = g.scene; defer { g.stop() }; var cases: [String: Int] = [:]
    for i in s.pages.indices where (1..<most).contains(s.everything(in: s.pages[i]).count) { try autoreleasepool { let page = try s.page(i); s.shown = page; defer { s.shown = nil }; var l: [(Node, String)] = [], seen = 0
      func walk(_ n: Node) { seen += 1; if seen > 30_000 { return }; let k = kinds(s, n), t = n.p.type ?? "-"; if n.p.size != nil, k.contains(where: { cases["\($0) \(t)", default: 0] < count }) { for q in k { cases["\(q) \(t)", default: 0] += 1 }; l.append((n, "\(t) (\(k.joined(separator: ", ")))")) }; for c in n.children { walk(c) } }
      for c in page.children { walk(c) }; for (n, k) in l { try autoreleasepool { try f(g, n, k) } } } } }
  /// `each`: how many layers of one type in one case. `only`: names of changes that should be tried.
  public static func run(_ u: URL, each: Int, only: String?, most: Int) throws -> Bool {
    setvbuf(stdout, nil, _IOLBF, 0); let g = try Engine(u), s = g.scene, a = g.archive; defer { g.stop() }; var slowest = (ms: 0.0, layers: 0, name: ""), tried = 0, refused: [String: Int] = [:], faults: [String: (n: Int, first: String)] = [:], strange = 0, cases: [String: Int] = [:]
    func fault(_ w: String, _ how: String) { if faults[w] == nil { faults[w] = (0, how); print("FAULT", w, "|", how) }; faults[w]!.n += 1 }
    let sizes = s.pages.indices.map { ($0, s.everything(in: s.pages[$0]).count) }.filter { $0.1 > 0 && $0.1 < most }.sorted { $0.1 > $1.1 }
    for (at, _) in sizes { try autoreleasepool { let page = try s.page(at); s.shown = page; defer { s.shown = nil }; var picked: [(Node, [String])] = [], seen = 0
      func walk(_ n: Node) { seen += 1; if seen > 30_000 { return }; if n.p.size != nil, n.parent != nil, n !== page { let k = kinds(s, n), t = n.p.type ?? "-"; if k.contains(where: { cases["\($0) \(t)", default: 0] < each }) { for q in k { cases["\(q) \(t)", default: 0] += 1 }; picked.append((n, k)) } }; for c in n.children { walk(c) } }
      for c in page.children { walk(c) }
      let list = ops(s).filter { o in only.map { o.name.range(of: $0, options: .regularExpression) != nil } ?? true }
      let mark = ProcessInfo.processInfo.environment["REAL_FRESH"], deep = mark != nil; var wrong = Set<Int>()
      // The other layers that are looked at, as they are now. Nothing that is done to one of them and taken back may leave a trace in another.
      var others: [(host: Node, name: String, was: [[(String, String)]])] = []; for (n, k) in picked { var h = n; while h.insideInstance, let q = h.parent { h = q }; if !others.contains(where: { $0.host === h }) { let l = all(s, h); if l.count < (deep ? 300_000 : 400) { others.append((h, "\(h.p.type ?? "-") (\(k.joined(separator: ", ")))", l)) } } }
      if let mark { let there = picked.filter { "\($0.0.p.type ?? "-") (\($0.1.joined(separator: ", ")))".contains(mark) }.map { n, _ -> Node in var h = n; while h.insideInstance, let q = h.parent { h = q }; return h }; others.removeAll { o in !there.contains { $0 === o.host } }; if others.isEmpty { return }; print("  page \(at), watching", others.map { "\($0.name) of \($0.was.count) layers" }) }
      if deep { for (j, o2) in others.enumerated() { if let h = try? s.layer(o2.host.index), case let d = differ(o2.was, all(s, h)), !d.isEmpty { wrong.insert(j); print("  other from the start:", o2.name, d.joined(separator: "; ").prefix(200)) } } }
      // Undoing can put other objects in the place of layers in a copy. So each is looked up again by where it stood; the old one would be cut off from what is around it.
      func way(_ n: Node) -> [Int] { var out: [Int] = [], k = n; while let q = k.parent { out.insert(q.children.firstIndex { $0 === k } ?? -1, at: 0); k = q }; return out }
      func find(_ l: [Int]) -> Node? { var k = page; for i in l { guard k.children.indices.contains(i) else { return nil }; k = k.children[i] }; return k }
      let ways = picked.map { way($0.0) }
      for (at2, (old2, k)) in picked.enumerated() { autoreleasepool {
        guard let n = old2.top === page ? old2 : find(ways[at2]), n.index == old2.index else { strange += 1; return }
        var host = n; while host.insideInstance, let q = host.parent { host = q }; let scope = host, tag = "\(n.p.type ?? "-") (\(k.joined(separator: ", ")))"
        func fresh() -> [[(String, String)]] { (try? s.layer(scope.index)).map { all(s, $0) } ?? [] }
        let was = all(s, scope), before = s.doc.edits, start = differ(was, fresh()); if !start.isEmpty { strange += 1; fault("before any change", "\(tag): \(start.joined(separator: "; "))"); return }
        let f = n.pageFrame.insetBy(dx: -60, dy: -60), area = CGRect(x: f.minX.rounded(), y: f.minY.rounded(), width: min(f.width, 700).rounded(.up), height: min(f.height, 700).rounded(.up))
        func picture() -> [UInt8] { guard area.width > 0, area.width.isFinite, let im = Painter(s, a).pass(page, area, 1, Painter.Job(held: [:], pause: { true }))?.image, let d = im.dataProvider?.data as Data? else { return [] }; return Array(d) }
        let old = picture()
        for o in list where o.fits(n) { autoreleasepool {
          /// What is left on the screen once nothing is changed any more, here and in the other layers.
          func traces(_ how: String) {
            let here = differ(all(s, scope), was); if !here.isEmpty { fault("\(o.name): \(how), it shows otherwise", "\(tag): \(here.joined(separator: "; "))") }
            for (j, o2) in others.enumerated() where o2.host !== scope { let now = all(s, o2.host), d = differ(now, o2.was); if !d.isEmpty { fault("\(o.name): \(how), another layer shows otherwise", "\(tag) changed \(o2.name): \(d.joined(separator: "; "))"); others[j].was = now } }
            // The same read anew from the file. Takes long, so only when asked for.
            if deep { for (j, o2) in others.enumerated() { guard let h = try? s.layer(o2.host.index) else { continue }; let d = differ(o2.was, all(s, h)); if !d.isEmpty, wrong.insert(j).inserted { fault("\(o.name): \(how), read anew it is another", "\(tag) changed \(o2.name): \(d.joined(separator: "; "))") } } } }
          tried += 1; let first = g.painter.affected([n.reach]); let st: Step
          do { let t = s.turned(around: [n]); st = t.isEmpty ? try o.run(n) : try s.recorded { _ = try s.settle(t); _ = try o.run(n) } } catch { if let x = error as? Refusal { refused[x.message, default: 0] += 1 } else { fault("\(o.name): error", "\(tag): \(error)") }; if s.doc.edits.filter({ !$0.value.isEmpty }) != before.filter({ !$0.value.isEmpty }) { fault("\(o.name): left something behind when refused", tag) }; traces("refused"); return }
          if st.isEmpty { traces("nothing done"); return }
          let there = scope.parent?.children.contains { $0 === scope } == true; if there { let d = differ(all(s, scope), fresh()); if !d.isEmpty, ProcessInfo.processInfo.environment["REAL_RAW"] != nil, n.p.type == "INSTANCE" { raw(s, n) }
          if !d.isEmpty { fault("\(o.name): shown otherwise than written", "\(tag): \(d.joined(separator: "; "))") } }
          // Everything that looks different has to be painted again.
          let news = s.renewed.filter { $0.root === page && !$0.rect.isNull }.map(\.rect); s.renewed = []; let came = st.changed + st.parents.flatMap { p in let w = Set(p.before.map(ObjectIdentifier.init)); return p.node.children.filter { !w.contains(ObjectIdentifier($0)) } }, t9 = DispatchTime.now().uptimeNanoseconds, left = s.left(by: st, on: page), spent = Double(DispatchTime.now().uptimeNanoseconds - t9) / 1e6, spots = (first + g.painter.affected(news + left) + g.painter.affected(came.filter { $0.top === page }.map(\.reach))).map { $0.insetBy(dx: -1.5, dy: -1.5) }
          if spent > slowest.ms { slowest = (spent, st.changed.count, o.name) }
          if old.count > 0, !st.changed.contains(where: { $0 === page }) { let new = picture(), w = Int(area.width), row = old.count / Int(area.height); if new.count == old.count { var lost = 0; for y in 0..<Int(area.height) { for x in 0..<w { let i = y * row + x * 4; if (0..<3).contains(where: { abs(Int(old[i + $0]) - Int(new[i + $0])) > 12 }) { let q = CGPoint(x: area.minX + CGFloat(x) + 0.5, y: area.minY + CGFloat(y) + 0.5); if !spots.contains(where: { $0.contains(q) }) { lost += 1 } } } }; if lost > 6 { fault("\(o.name): not painted again", "\(tag): \(lost) pixels") } } }
          let back = s.revert(st, a); if s.doc.edits.filter({ !$0.value.isEmpty }) != before.filter({ !$0.value.isEmpty }) { fault("\(o.name): undone, the file differs", tag) }; 
          traces("undone")
          if !old.isEmpty, picture() != old { fault("\(o.name): undone, the picture differs", tag) }; _ = back } } } } } }
    print("cases: " + cases.sorted { $0.value > $1.value }.prefix(60).map { "\($0.key) \($0.value)" }.joined(separator: ", ")); print("refused: " + refused.sorted { $0.value > $1.value }.map { "\($0.value) × \($0.key)" }.joined(separator: "; "))
    for (w, x) in faults.sorted(by: { $0.value.n > $1.value.n }) { print("  \(x.n) × \(w)") }
    print(String(format: "old places worked out in %.2f ms at most, for %d layers", slowest.ms, slowest.layers), "(\(slowest.name))")
    print("\(tried) changes tried on \(cases.values.reduce(0, +)) cases, \(faults.count) kinds of faults, \(strange) layers left out"); return faults.isEmpty }
}
private extension Node {
  /// In a copy that shows its component larger or smaller.
  var ancestorScaled: Bool { var k: Node? = insideInstance ? nearest : nil; while let c = k { if let f = c.p.factor, abs(f - 1) > 1e-6 { return true }; k = c.insideInstance ? c.nearest : nil }; return false }
}
