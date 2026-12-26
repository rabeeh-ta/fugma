import Foundation
import CoreGraphics

/// Layers copied in Figma and pasted here. For figtool.
public enum FigmaClipChecks {
  /// A layer and what is in it, in words: place, size, and whether there is something to draw.
  static func tell(_ n: Node, _ deep: Int = 0, places: Bool = true) -> String {
    let p = n.p, z = p.size ?? .zero, t = p.transform ?? .identity; func f(_ v: CGFloat) -> String { String(format: "%.1f", v == 0 ? 0 : v) }
    return String(repeating: " ", count: deep) + "\(p.type ?? "") \(p.name ?? "") \(places ? "\(f(t.tx)),\(f(t.ty)) " : "")\(f(z.width))x\(f(z.height)) \(p.text ?? "") letters \(p.glyphs?.count ?? 0) fills \(p.fills?.count ?? 0) strokes \(p.strokes?.count ?? 0)\(n.isShape || p.type == "LINE" ? " drawn \(p.fillGeo?.count ?? 0) \(p.strokeGeo?.count ?? 0)" : "")\(p.visible == false ? " hidden" : "")\n" + n.children.map { tell($0, deep + 1, places: true) }.joined() }
  static func picture(_ s: Scene, _ a: Archive, _ n: Node, _ k: CGFloat = 1) -> [UInt8] {
    guard var top = Optional(n) else { return [] }; while let u = top.parent { top = u }; let r = n.pageFrame.insetBy(dx: -4, dy: -4); let q = Painter(s, a)
    guard let im = q.pass(top, r, k, Painter.Job(held: [:], pause: { true }))?.image, let d = im.dataProvider?.data as Data? else { return [] }; return Array(d) }
  static func differ(_ a: [UInt8], _ b: [UInt8]) -> Int { a.count != b.count ? -1 : stride(from: 0, to: a.count, by: 4).reduce(0) { o, i in o + ((0..<3).contains { abs(Int(a[i + $0]) - Int(b[i + $0])) > 40 } ? 1 : 0) } }

  public static func run(_ dir: URL, samples: URL?) throws -> Bool {
    var good = 0, bad = 0; func check(_ w: String, _ b: Bool, _ more: @autoclosure () -> String = "") { if b { good += 1 } else { bad += 1; print("FAIL", w, more()) } }
    func refused(_ w: String, _ f: () throws -> Void) { do { try f(); check(w, false, "was not refused") } catch { check(w, error is Refusal, "\(error)") } }
    let fm = FileManager.default; try fm.createDirectory(at: dir, withIntermediateDirectories: true); let files = (0..<4).map { _ in dir.appendingPathComponent("clip-\(UUID().uuidString).fig") }; defer { for f in files { try? fm.removeItem(at: f) } }
    func open(_ u: URL) throws -> (Engine, Node) { try Blank.write(to: u); let e = try Engine(u), p = try e.scene.page(0); e.scene.shown = p; return (e, p) }

    let (g, page) = try open(files[0]), s = g.scene; defer { g.stop() }
    func made(_ f: () throws -> Node) throws -> Node { var n: Node!; _ = try s.recorded { n = try f() }; return n }
    func box(_ t: String, _ name: String, _ r: CGRect, _ p: Node? = nil) throws -> Node { try made { try s.create(t, name: name, in: p ?? page, frame: r) } }
    func words(_ t: String, _ at: CGPoint, _ p: Node? = nil, wide: CGFloat? = nil, size: CGFloat = 16) throws -> Node { try made { var m = TextModel(); m.base.size = size; m.replace(0..<0, with: t, style: 0); if let wide { m.autoSize = 2; m.box = CGSize(width: wide, height: 20) } else { m.autoSize = 1 }; return try s.createText(m, in: p ?? page, at: at) } }
    let rect = try box("ROUNDED_RECTANGLE", "Box", CGRect(x: 0, y: 0, width: 80, height: 60)); _ = try s.change([(rect, [.fill([1, 0, 0]), .radius(12), .paint(.strokes, .add), .strokeWeight(3)])])
    let star = try made { try s.create(true, in: page, frame: CGRect(x: 100, y: 0, width: 60, height: 60)) }, poly = try made { try s.create(false, in: page, frame: CGRect(x: 180, y: 0, width: 60, height: 60), count: 6) }
    let oval = try box("ELLIPSE", "Oval", CGRect(x: 260, y: 0, width: 90, height: 60)), line = try box("LINE", "Line", CGRect(x: 0, y: 90, width: 120, height: 0)); _ = try s.change([(line, [.paint(.strokes, .add), .strokeWeight(4)])])
    let one = try box("ROUNDED_RECTANGLE", "One", CGRect(x: 400, y: 0, width: 60, height: 60)), two = try box("ELLIPSE", "Two", CGRect(x: 430, y: 20, width: 60, height: 60)), both = try s.combine([one, two], .subtract).1
    let short = try words("Words here", CGPoint(x: 0, y: 120)), long = try words("A longer text that takes a few lines in its box", CGPoint(x: 0, y: 160), wide: 120)
    // A component with a row in it, shown larger, with other words, and with a part hidden.
    let row = try box("FRAME", "Row", CGRect(x: 0, y: 300, width: 200, height: 40)), icon = try box("ELLIPSE", "Icon", CGRect(x: 0, y: 0, width: 16, height: 16), row), label = try words("Label", .zero, row)
    _ = try s.change([(row, [.fill([0.8, 0.9, 1]), .flow(.direction(1)), .flow(.gap(8)), .flow(.pads([8, 8, 8, 8])), .flow(.size(0, .hug)), .flow(.size(1, .hug))])]); _ = icon; _ = label
    let main = try s.makeComponent([row]).1; func copy(_ x: CGFloat) throws -> Node { try s.placeCopy(of: main.index, in: page, at: CGPoint(x: x, y: 400)).1 }
    let plain = try copy(100), other = try copy(300), less = try copy(500); _ = try s.changeText(other.children[1]) { s in var m = try s.textModel(other.children[1]); m.replace(0..<m.chars.count, with: "A much longer label", style: 0); try s.write(other.children[1], m) }; _ = try s.change([(less.children[0], [.visible(false)])])
    // One whose layers hold on to its sides.
    let card = try box("FRAME", "Card", CGRect(x: 0, y: 500, width: 100, height: 80)), dot = try box("ROUNDED_RECTANGLE", "Dot", CGRect(x: 80, y: 60, width: 10, height: 10), card), bar = try box("ROUNDED_RECTANGLE", "Bar", CGRect(x: 10, y: 10, width: 80, height: 10), card)
    _ = try s.change([(dot, [.flow(.hold(across: 1, down: 1))]), (bar, [.flow(.hold(across: 3, down: 0))])]); let card0 = try s.makeComponent([card]).1, wide = try s.placeCopy(of: card0.index, in: page, at: CGPoint(x: 300, y: 540)).1; _ = try s.change([(wide, [.resize(CGSize(width: 180, height: 120))])])
    let all = [rect, star, poly, oval, line, both, short, long, plain, other, less, wide]

    // What Fugma writes, read again and pasted in another file, with what Figma leaves out worked out anew.
    let parcel = try s.parcel(s.copied(all), g.archive), html = try FigmaClip.html(parcel, bare: true); check("known by its marks", FigmaClip.isOne(html) && !FigmaClip.isOne(Data("<p>figma</p>".utf8)))
    let clip = try FigmaClip(html); check("all of them", clip.parcel.count == all.count, "\(clip.parcel.count)"); check("nothing is missing", clip.pictures == 0 && clip.fonts.isEmpty, "\(clip.pictures) \(clip.fonts)"); let around = all.reduce(CGRect.null) { $0.union($1.pageFrame) }; check("the box around them", abs(clip.box.minX - around.minX) < 1.6 && abs(clip.box.width - around.width) < 1.6, "\(clip.box) \(around)")
    let (h, there) = try open(files[1]), t = h.scene; defer { h.stop() }; func now() -> String { there.children.map { tell($0) }.joined() }; let empty = now()
    let (st, new) = try t.paste(clip.parcel, into: there, above: nil, h.archive) { $0 }; check("as many layers", new.count == all.count)
    for (a, b) in zip(s.tops(all), new) { let x = tell(a), y = tell(b); check("\(a.p.name ?? ""): the same", x == y, "\n\(x)\(y)"); let d = differ(picture(s, g.archive, a), picture(t, h.archive, b)); check("\(a.p.name ?? ""): looks the same", d >= 0 && d < 12, "\(d)") }
    let full = now(), records = t.heads.count, back = t.revert(st, h.archive); check("one undo", now() == empty); _ = t.revert(back, h.archive); check("and again", now() == full)
    // Once more: the components are there already. A changed one comes along as another.
    func parts() -> Int { t.heads.indices.filter { t.kind($0) == "SYMBOL" && !t.isGone($0) }.count }
    let had = parts(); check("both components came along", had == 2, "\(had)"); let again = try FigmaClip(html); check("the same marks", again.parcel.marks == clip.parcel.marks && !again.parcel.marks.isEmpty); _ = try t.paste(again.parcel, into: there, above: nil, h.archive) { $0 }; check("pasted twice, the components stay two", parts() == had, "\(parts())"); check("and there are more layers", t.heads.count > records)
    // For another selection the same component is written differently, but is the same.
    do { let x = try s.parcel(s.copied([plain]), g.archive), c = try FigmaClip(FigmaClip.html(x, bare: true)); check("one component", c.parcel.componentCount == 3, "\(c.parcel.componentCount)") }
    // A picture isn't on the clipboard, only its name, and a font can be missing here.
    do { let f = try box("FRAME", "Profile", CGRect(x: 0, y: 700, width: 240, height: 120)), pic = try box("ROUNDED_RECTANGLE", "Photo", CGRect(x: 16, y: 16, width: 64, height: 64), f); _ = try s.fill([pic], with: Photo(StyleCopyChecks.picture(), name: "Photo"), .fills, at: 0, g.archive)
      let odd = try made { var m = TextModel(); m.base.size = 20; m.replace(0..<0, with: "Letters of another font", style: 0); m.autoSize = 2; m.box = CGSize(width: 120, height: 48); let n = try s.createText(m, in: f, at: CGPoint(x: 96, y: 16)); try s.patch(n.index, ["fontName": encoded(text: "No Such Font") + encoded(text: "Regular") + encoded(text: "")]); return n }
      let x = try FigmaClip.html(s.parcel(s.copied([f, plain, wide]), g.archive), bare: true), c = try FigmaClip(x); check("one picture is missing", c.pictures == 1, "\(c.pictures)"); check("and one font", c.fonts.count == 1 && c.fonts[0].hasPrefix("No Such Font"), "\(c.fonts)")
      let (st, l) = try t.paste(c.parcel, into: there, above: nil, h.archive) { $0 }; let card = l.first { $0.p.name == "Profile" }; check("pasted all the same", l.count == 3 && card?.children.count == 2); if let w = card?.children.last { let m = try t.textModel(w); check("the font keeps its name", m.base.family == "No Such Font" && (w.p.glyphs?.count ?? 0) > 10 && w.p.size == odd.p.size, "\(m.base.family) \(w.p.glyphs?.count ?? 0) \(w.p.size ?? .zero)") }; _ = t.revert(st, h.archive)
      if let u = ProcessInfo.processInfo.environment["TERN_CLIP_OUT"] { try x.write(to: URL(fileURLWithPath: u)) } }
    // The panel asks where a component lives. One that came along with a copy is in no page of this file, and the way up to it has to end.
    for i in t.heads.indices where t.kind(i) == "SYMBOL" && !t.isGone(i) { check("a component that came along: in no page", t.mainPlace(i) == .library, "\(t.mainPlace(i))") }
    check("nothing to bring back, the component is there", new.filter { $0.p.type == "INSTANCE" }.allSatisfy { !t.canRestore($0) })
    // An icon that a property swaps, three instances deep. It is made to fit once, not once for each of them.
    do { func icon(_ name: String, _ z: CGFloat, _ x: CGFloat) throws -> Node { let f = try box("FRAME", name, CGRect(x: x, y: 1000, width: z, height: z)), d = try box("ROUNDED_RECTANGLE", "Mark", CGRect(x: z / 4, y: z / 4, width: z / 2, height: z / 2), f); _ = try s.change([(d, [.flow(.hold(across: 4, down: 4))])]); return try s.makeComponent([f]).1 }
      func holder(_ name: String, _ k: Node, _ y: CGFloat) throws -> Node { let f = try box("FRAME", name, CGRect(x: 0, y: y, width: 80, height: 40)), i = try s.placeCopy(of: k.index, in: f, at: CGPoint(x: 20, y: 20)).1; _ = i; return try s.makeComponent([f]).1 }
      let first = try icon("Tick 20", 20, 0), second = try icon("Cross 16", 16, 60), button = try holder("Button", first, 1100), swap = try s.makeProperty(button.children[0], .component, name: "Icon").1, bar = try holder("Bar", button, 1200); _ = try s.setProperty(bar.children[0], swap, .component(second.index))
      let sheet = try holder("Sheet", bar, 1300), top = try s.placeCopy(of: sheet.index, in: page, at: CGPoint(x: 400, y: 1300)).1; func mark(_ n: Node) -> Node { var k = n; while let q = k.children.first { k = q }; return k }
      check("the icon fits its room", mark(top).p.size == CGSize(width: 10, height: 10) && mark(top).p.transform?.tx == 5, tell(top)); let c = try FigmaClip(FigmaClip.html(s.parcel(s.copied([top]), g.archive), bare: true)), l = try t.paste(c.parcel, into: there, above: nil, h.archive) { $0 }.1; check("an icon in three instances", l.first.map { tell($0) } == tell(top), "\n\(tell(top))\(l.first.map { tell($0) } ?? "nothing")") }
    // A layer placed by hand in a card with auto layout, that holds on to its right side, in an instance that is wider than its component. And that one in another.
    do { let f = try box("FRAME", "Notice", CGRect(x: 0, y: 1500, width: 160, height: 60)), body = try box("ROUNDED_RECTANGLE", "Body", CGRect(x: 0, y: 0, width: 100, height: 20), f), close = try box("ELLIPSE", "Close", CGRect(x: 140, y: 4, width: 12, height: 12), f); _ = body
      _ = try s.change([(f, [.flow(.direction(2)), .flow(.pads([10, 10, 10, 10])), .flow(.size(0, .fixed)), .flow(.size(1, .hug))])]); _ = try s.change([(close, [.flow(.absolute(true))])]); _ = try s.change([(close, [.flow(.hold(across: 2, down: 0))])]); _ = try s.change([(close, [.move(CGPoint(x: 140, y: 4))])]); let card = try s.makeComponent([f]).1
      let outer = try box("FRAME", "Window", CGRect(x: 0, y: 1600, width: 300, height: 120)), inner = try s.placeCopy(of: card.index, in: outer, at: CGPoint(x: 150, y: 50)).1; _ = try s.change([(inner, [.resize(CGSize(width: 260, height: inner.p.size!.height))])]); let window = try s.makeComponent([outer]).1, top = try s.placeCopy(of: window.index, in: page, at: CGPoint(x: 600, y: 1650)).1
      func at(_ n: Node) -> CGFloat? { n.p.name == "Close" ? n.p.transform?.tx : n.children.lazy.compactMap(at).first }; check("the close button moved with the side", at(top) == 240, tell(top)); let c = try FigmaClip(FigmaClip.html(s.parcel(s.copied([top]), g.archive), bare: true)), l = try t.paste(c.parcel, into: there, above: nil, h.archive) { $0 }.1; check("also when it is worked out anew", l.first.map { tell($0) } == tell(top), "\n\(tell(top))\(l.first.map { tell($0) } ?? "nothing")") }
    // A text that wears a style, with settings of its own left from before. The style doesn't mention them, so they don't count.
    do { let from = try words("Body", CGPoint(x: 0, y: 1800)), n = try words("Wears it", CGPoint(x: 0, y: 1840)); let body = try s.newStyle("Body", from: from, .text).1; _ = try s.wear([n], .text, body); let high = n.p.size!.height
      _ = try made { try s.patch(n.index, ["leadingTrim": encoded(1), "textCase": encoded(1), "textDecoration": encoded(1)]); return n }; let m = try s.textModel(n.index); check("what a style leaves out is as usual", !m.snug && m.base.textCase == 0 && s.laid(m)?.size.height == high, "\(m.snug) \(m.base.textCase) \(high)")
      let c = try FigmaClip(FigmaClip.html(s.parcel(s.copied([n]), g.archive), bare: true)), l = try t.paste(c.parcel, into: there, above: nil, h.archive) { $0 }.1; check("also in another file", try l.first.map { let k = try t.textModel($0.index); return !k.snug && k.base.textCase == 0 && $0.p.size?.height == high } == true, l.first.map { tell($0) } ?? "nothing") }
    // Styles that came along from a library: layers name them by their key, not by a number.
    do { let u = dir.appendingPathComponent("clip-\(UUID().uuidString).fig"); defer { try? fm.removeItem(at: u) }; let key = String(repeating: "5a", count: 20), hue = String(repeating: "c3", count: 20)
      let from = try words("Heading", CGPoint(x: 0, y: 2000), size: 28), n = try words("From a library", CGPoint(x: 0, y: 2060)), area = try box("ROUNDED_RECTANGLE", "Area", CGRect(x: 300, y: 2060, width: 40, height: 40)), paint = try box("ROUNDED_RECTANGLE", "Paint", CGRect(x: 300, y: 2000, width: 40, height: 40)); _ = try s.change([(paint, [.fill([0, 0, 1])])])
      let a = try s.newStyle("Heading", from: from, .text).1, b = try s.newStyle("Blue", from: paint, .fill).1; _ = try made { for (st, k) in [(a, key), (b, hue)] { try s.patch(st.node, ["key": encoded(text: k), "version": encoded(text: "1:1")]) }; return n }
      _ = try s.wear([n], .text, s.style(at: a.node)!); _ = try s.wear([area], .fill, s.style(at: b.node)!); check("named by its key", try s.fields("StyleId", s.own(n.index)["styleIdForText"] ?? Data([0]))["assetRef"] != nil && s.own(area.index)["styleIdForFill"].map { try s.fields("StyleId", $0)["guid"] == nil } == true)
      // The layer's own numbers are old: the style counts.
      _ = try made { try s.patch(n.index, ["fontSize": encoded(CGFloat(11))]); try s.patch(area.index, ["fillPaints": s.own(rect.index)["fillPaints"]]); return n }; try s.export(from: g.archive, to: u)
      let e = try Engine(u), q = try e.scene.page(0), z = e.scene; defer { e.stop() }; z.shown = q; func find(_ t: String) -> Node { q.children.first { $0.p.name == t }! }; let w = find("From a library"), m = try z.textModel(w.index)
      check("a text wears it after opening", m.sharesStyle && m.base.size == 28, "\(m.sharesStyle) \(m.base.size)"); check("and so does a fill", find("Area").p.fillStyle != nil && find("Area").p.fills?.first?.color == [0, 0, 1, 1], "\(find("Area").p.fills?.first?.color ?? [])")
      let both = try z.paste(z.parcel(z.copied([w, find("Area")]), e.archive), into: q, above: nil, e.archive) { $0.concatenating(CGAffineTransform(translationX: 0, y: 200)) }.1; check("copies keep their styles", try both.count == 2 && z.textModel(both[0].index).sharesStyle && both[1].p.fillStyle != nil)
      let c = try FigmaClip(FigmaClip.html(z.parcel(z.copied([w, find("Area")]), e.archive), bare: true)), far = try t.paste(c.parcel, into: there, above: nil, h.archive) { $0 }.1; check("a file without them gets the look", try far.count == 2 && t.textModel(far[0].index).base.size == 28 && far[1].p.fills?.first?.color == [0, 0, 1, 1])
      _ = try z.changeText(w) { k in var m = try k.textModel(w); try k.restyle(&m, nil, .size(40)); try k.write(w, m) }; let now = try z.textModel(w.index); check("another size takes the style off", !now.sharesStyle && now.base.size == 40, "\(now.sharesStyle) \(now.base.size)")
      withExtendedLifetime(q) {} }
    // What can't be read
    refused("no layers in it") { _ = try FigmaClip(Data("<meta charset=\"utf-8\">".utf8)) }; refused("not what it says") { _ = try FigmaClip(Data("<!--(figma)QUJDREVGR0hJSktMTU5PUA==(/figma)-->".utf8)) }
    for part in [3, 2] { let cut = html.prefix(html.count * (part - 1) / part) + Data("(/figma)".utf8); refused("cut off after \(part - 1) of \(part)") { _ = try FigmaClip(Data(cut)) } }
    do { let e = try FigmaClip(FigmaClip.html(parcel)); let (st, l) = try t.paste(e.parcel, into: there, above: nil, h.archive) { $0 }; check("with outlines and letters in it", zip(s.tops(all), l).allSatisfy { tell($0) == tell($1) }); _ = t.revert(st, h.archive) }
    try t.export(from: h.archive, to: files[2]); do { let e = try Engine(files[2]), q = try e.scene.page(0); defer { e.stop() }; check("saved and opened again", q.children.count == there.children.count && zip(q.children, there.children).allSatisfy { tell($0) == tell($1) }); withExtendedLifetime(e) {} }

    // Real ones, copied in Figma.
    if let samples { let l = try fm.contentsOfDirectory(at: samples, includingPropertiesForKeys: nil).filter { $0.pathExtension == "html" }.sorted { $0.path < $1.path }; check("there are samples", !l.isEmpty)
      let (k, sheet) = try open(files[3]); defer { k.stop() }
      for u in l { let name = u.deletingPathExtension().deletingPathExtension().lastPathComponent
        do { let c = try FigmaClip(Data(contentsOf: u)), r = try k.scene.paste(c.parcel, into: sheet, above: nil, k.archive) { $0 }; check(name, !r.1.isEmpty); let p: [UInt8] = r.1.first.map { picture(k.scene, k.archive, $0) } ?? []; var inks = Set<Int>(); for i in stride(from: 0, to: p.count, by: 4) { let a = Int(p[i + 2]) << 16, b = Int(p[i + 1]) << 8; inks.insert(a | b | Int(p[i])) }
          check(name + ": something to see", inks.count > 1); let told: String = r.1.map { tell($0) }.joined(separator: " | ").replacingOccurrences(of: "\n", with: " / "), shades: [String] = inks.sorted().prefix(6).map { String(format: "%06X", $0) }; print("  \(name): \(told)components \(c.parcel.componentCount), colors \(shades)") } catch { check(name, false, "\(error)") } }
      withExtendedLifetime(k) {} }
    print("figmaclip: \(good) checks passed, \(bad) failed"); return withExtendedLifetime((g, h)) { bad == 0 } }

  /// How close what is worked out comes to what Figma worked out itself, on a real design. Only counts are printed.
  /// `only`: one design, with the way to every layer that is off.
  public static func compare(_ url: URL, only: Int? = nil) throws {
    let g = try Engine(url), s = g.scene; defer { g.stop() }; var layers = 0, copies = 0, off = 0, texts = 0, glyphs = 0, worst: CGFloat = 0, failed = 0, slow = 0.0, tops = 0, differing = 0, mains = 0, kinds: [String: Int] = [:], ex: [String: [String]] = [:], blind = 0, whole = (0, 0, 0)
    func show(_ k: String, _ t: String) { if ex[k, default: []].count < 4 { ex[k, default: []].append(t) } }
    for i in s.pages.indices { let page = try s.page(i); defer { withExtendedLifetime(page) {} }
      for n in page.children where n.p.size != nil && n.p.visible != false && (only == nil || only == n.index) { guard tops < 400 else { break }
        if s.holdsMain(n.index) { mains += 1; continue }; tops += 1     // a main component is pasted as an instance, so there is nothing to compare
        do { let html = try FigmaClip.html(s.parcel(s.copied([n]), g.archive), bare: true), at = Date(), c = try FigmaClip(html); slow = max(slow, Date().timeIntervalSince(at))
          let u = FileManager.default.temporaryDirectory.appendingPathComponent("clip-\(UUID().uuidString).fig"); try Blank.write(to: u); defer { try? FileManager.default.removeItem(at: u) }; let e = try Engine(u), p = try e.scene.page(0); defer { e.stop() }; e.scene.shown = p
          guard let m = try e.scene.paste(c.parcel, into: p, above: nil, e.archive, place: { $0 }).1.first else { failed += 1; show("not pasted", "#\(n.index)"); continue }; var here = 0, seen = 0
          // Without its font a text gets other lines, and everything around it another place. Such designs say little.
          func full(_ a: Node) -> Bool { seen += 1; if a.p.type == "TEXT", let m = try? s.textModel(a), !m.missingFonts.isEmpty { return false }; return a.children.allSatisfy(full) }; let fonts = full(n)
          // Figma doesn't work out what is in a hidden layer, so there is nothing to compare it with.
          func walk(_ a: Node, _ b: Node, _ inside: Bool, _ gone: Bool) { let gone = gone || a.p.visible == false; layers += 1; if a.p.type == "INSTANCE" { copies += 1 }; let x = a.p.size ?? .zero, y = b.p.size ?? .zero, v = a.p.transform ?? .identity, w = b.p.transform ?? .identity
            let size: CGFloat = max(abs(x.width - y.width), abs(x.height - y.height)), moved: CGFloat = a === n ? 0 : max(abs(v.tx - w.tx), abs(v.ty - w.ty)), d = max(size, moved)
            if d > 1.5, !gone, only != nil { func say(_ q: Node) -> String { let z = q.p.size ?? .zero, t = q.p.transform ?? .identity; return "\(q.p.type ?? "")#\(q.index) \(String(format: "%.2fx%.2f at %.2f,%.2f", z.width, z.height, t.tx, t.ty)) k\(String(format: "%.3f", q.p.factor ?? 1)) stack \(q.p.stack ?? 0) \(q.sizing(0))/\(q.sizing(1))\(q.p.swapped == nil ? "" : " swapped")" }; var way: [String] = [], q: Node? = a, r: Node? = b; while let x = q, let y = r, x.p.type != "CANVAS" { way.append(say(x) + "  |  " + say(y)); q = x.parent; r = y.parent }; print("off by \(d)\n    " + way.joined(separator: "\n    ")) }
            if d > 1.5, !gone, fonts { off += 1; here += 1; worst = max(worst, d); let k: String = (inside ? "in a copy, " : "") + (a.p.type ?? ""); kinds[k, default: 0] += 1
              if here == 1 || inside { func r(_ q: Node) -> String { let z = q.p.size ?? .zero, t = q.p.transform ?? .identity; return "\(Int(z.width.rounded()))x\(Int(z.height.rounded())) at \(Int(t.tx.rounded())),\(Int(t.ty.rounded()))" }; show(k, "#\(a.index) in #\(n.index), Figma \(r(a)), here \(r(b))") } }
            if a.p.type == "TEXT" { texts += 1; if let m = try? s.textModel(a), !m.missingFonts.isEmpty { blind += 1 } else if !gone, a.p.glyphs?.count != b.p.glyphs?.count { glyphs += 1; show("other letters", "#\(a.index) in #\(n.index) \(a.p.glyphs?.count ?? -1) \(b.p.glyphs?.count ?? -1)") } }
            if a.children.count != b.children.count { failed += 1; show("other layers in it", "#\(a.index) \(a.p.type ?? "") in #\(n.index) \(a.children.count) \(b.children.count)"); return }; for (q, r) in zip(a.children, b.children) { walk(q, r, inside || a.p.type == "INSTANCE", gone) } }
          walk(n, m, false, false); if here > 0 { differing += 1 }; if fonts { whole.0 += 1; whole.1 += seen; whole.2 += here } } catch { failed += 1; show("refused: \((error as? Refusal)?.message ?? "\(error)")", "#\(n.index)") } } }
    let most: String = kinds.sorted { $0.value > $1.value }.prefix(6).map { "\($0.key) \($0.value)" }.joined(separator: ", ")
    print("\(tops) designs (\(mains) with main components left out), \(whole.0) of them with all their fonts: \(whole.1) layers, \(whole.2) more than 1.5 off, in \(differing) designs; \(layers) layers in all, \(copies) copies; worst \(Int(worst)), \(most); \(texts) texts, \(blind) without their font, \(glyphs) others with other letters; \(failed) failed; slowest to read \(Int(slow * 1000)) ms"); for (k, l) in ex.sorted(by: { $0.key < $1.key }) { print("  \(k): " + l.joined(separator: "; ")) } }
}
