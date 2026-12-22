import Foundation
import CoreGraphics


/// Command-line checks for text. figtool file textsurvey : which fields real text layers carry
public func textTool(_ a: [String], _ zip: Archive, _ doc: FigDocument, _ scene: Scene) throws {
  guard a.count > 2, a[2].hasPrefix("text") else { return }
  let kind = try scene.typeID("TEXT"), all = scene.heads.indices.filter { doc.columns.type[$0] == Int32(kind) }
  if a[2] == "textsurvey" {
    var node: [String: Int] = [:], data: [String: Int] = [:], derived: [String: Int] = [:], vals: [String: Int] = [:], glyph: [String: Int] = [:], base: [String: Int] = [:], over: [String: Int] = [:], line: [String: Int] = [:]
    func num(_ d: Data) -> String { d.count > 40 ? "<\(d.count)>" : d.map { String(format: "%02x", $0) }.joined() }
    for i in all { try autoreleasepool {
      let f = try scene.fields("NodeChange", doc.bytes(i)); for k in f.keys { node[k, default: 0] += 1 }
      for k in ["textAutoResize", "textAlignHorizontal", "textAlignVertical", "textCase", "textDecoration", "leadingTrim", "textTruncation", "maxLines", "textUserLayoutVersion", "textExplicitLayoutVersion", "textBidiVersion", "fontVersion", "paragraphSpacing", "paragraphIndent", "lineHeight", "letterSpacing", "toggledOnOTFeatures", "toggledOffOTFeatures", "fontVariations", "textTracking", "emojiImageSet", "fontVariantNumericSpacing", "fontVariantCommonLigatures", "fontVariantContextualLigatures", "autoRename", "hangingPunctuation", "textWrapStyle"] { if let v = f[k] { vals["\(k)=\(num(v))", default: 0] += 1 } }
      if let t = f["textData"] { let g = try scene.fields("TextData", t); for k in g.keys { data[k, default: 0] += 1 }
        for o in try scene.items("NodeChange", g["styleOverrideTable"]) { for k in try scene.fields("NodeChange", o).keys { over[k, default: 0] += 1 } }
        for o in try scene.items("TextLineData", g["lines"]) { for (k, v) in try scene.fields("TextLineData", o) { line["\(k)=\(num(v))", default: 0] += 1 } } }
      if let t = f["derivedTextData"] { let g = try scene.fields("DerivedTextData", t); for k in g.keys { derived[k, default: 0] += 1 }
        for o in try scene.items("Glyph", g["glyphs"]).prefix(3) { glyph[try scene.fields("Glyph", o).keys.sorted().joined(separator: ","), default: 0] += 1 }
        for o in try scene.items("Baseline", g["baselines"]).prefix(3) { base[try scene.fields("Baseline", o).keys.sorted().joined(separator: ","), default: 0] += 1 } }
    } }
    func show(_ t: String, _ d: [String: Int]) { print("\n== \(t)"); for (k, v) in d.sorted(by: { $0.value > $1.value }).prefix(90) { print(v, k) } }
    print("text layers", all.count); show("node", node); show("textData", data); show("derived", derived); show("glyph", glyph); show("baseline", base); show("overrides", over); show("lines", line); show("values", vals); exit(0)
  }
  if a[2] == "textfonts" {
    var n: [String: (Int, Int)] = [:]
    for i in all { try autoreleasepool {
      let f = try scene.fields("NodeChange", doc.bytes(i)), v = try scene.read(f["fontName"]!) { r in "\(try r.string()) | \(try r.string()) | \(try r.string())" }
      var c = n[v] ?? (0, i); c.0 += 1; n[v] = c } }
    for (k, v) in n.sorted(by: { $0.value.0 > $1.value.0 }) { print(v.0, k, "#\(v.1)") }; exit(0)
  }
  if a[2] == "textfind" {   // one small example of each unusual kind
    var seen: [String: [Int]] = [:]
    for i in all { try autoreleasepool {
      let f = try scene.fields("NodeChange", doc.bytes(i)), t = try scene.fields("TextData", f["textData"] ?? Data([0])), d = try scene.fields("DerivedTextData", f["derivedTextData"] ?? Data([0]))
      let c = try t["characters"].map { try scene.read($0) { try $0.string() } } ?? "", lines = try scene.items("Baseline", d["baselines"]).count
      func put(_ k: String) { if c.utf16.count < 200, seen[k, default: []].count < 3 { seen[k, default: []].append(i) } }
      if c.unicodeScalars.contains(where: { $0.value > 0xFFFF }) { put("astral") }
      if c.unicodeScalars.contains(where: { $0.value >= 0x590 && $0.value < 0x700 }) { put("rtl") }
      if c.contains("\n") { put("newline") }; if lines > 1, !c.contains("\n") { put("wrap") }
      if c.hasSuffix(" ") { put("trailing") }
      if let v = f["textAlignHorizontal"] { put("alignH\(v[v.startIndex])") }; if let v = f["textAlignVertical"], v != Data([0]) { put("alignV\(v[v.startIndex])") }
      if let v = d["truncationStartIndex"], v != Data([1]) { put("truncated") }
      if d["decorations"] != nil { put("decor") }; if d["hyperlinkBoxes"] != nil { put("link") }
      if let v = f["textCase"], v != Data([0]) { put("case\(v[v.startIndex])") }; if f["leadingTrim"].map({ $0 != Data([0]) }) ?? false { put("trim") }
      if f["paragraphSpacing"].map({ $0 != Data([0]) }) ?? false { put("parSpace") }; if f["paragraphIndent"].map({ $0 != Data([0]) }) ?? false { put("parIndent") }
      if t["styleOverrideTable"] != nil { put("mixed") }; if c.isEmpty { put("empty") }
      if try scene.items("TextLineData", t["lines"]).contains(where: { let v = try scene.fields("TextLineData", $0)["lineType"]; return v != nil && v != Data([0]) }) { put("list") }
      if f["strokeGeometry"] != nil { put("strokeGeo") }; if f["variableConsumptionMap"] != nil { put("varmap") }
      if f["componentPropRefs"] != nil { put("propref") }; if f["textUserLayoutVersion"].map({ $0 != Data([5]) }) ?? false { put("ver\(f["textUserLayoutVersion"]!.first!)") }
      if let g = d["fallbackFonts"], g.count > 1 { put("fallback") }
    } }
    for (k, v) in seen.sorted(by: { $0.key < $1.key }) { for i in v { print("[\(k)] #\(i)", try scene.dump(node: i, skip: ["fillGeometry", "strokeGeometry", "pluginData", "editInfo", "parameterConsumptionMap", "styleIdForText", "fontVariantCommonLigatures", "fontVariantContextualLigatures", "commandsBlob"]), "\n") } }
    exit(0) }
  if a[2] == "textcompare" {   // our layout against the glyph positions stored in the file, for text nobody has touched
    let verbose = a.count > 3 ? Int(a[3])! : 0, only = a.count > 4 ? a[4] : ""
    var t: [String: Int] = [:], errs: [CGFloat] = [], ys: [CGFloat] = [], worst: [(CGFloat, Int, String)] = [], notes: [Int: String] = [:], byFont: [String: (n: Int, good: Int)] = [:], start = Date(), spent = 0.0
    func add(_ k: String) { t[k, default: 0] += 1 }
    for i in all { try autoreleasepool {
      let f = try scene.fields("NodeChange", doc.bytes(i)), m = try scene.textModel(f), d = try scene.fields("DerivedTextData", f["derivedTextData"] ?? Data([0]))
      guard !m.chars.isEmpty else { add("empty"); return }
      guard m.missingFonts.isEmpty else { add("font not here"); return }
      if m.hasLists { add("lists"); return }
      let old = try scene.read(f["derivedTextData"]!) { try scene.glyphs(.DerivedTextData, &$0) } ?? []
      let stored = try scene.items("Glyph", d["glyphs"]).map { g -> (x: CGFloat, y: CGFloat, adv: CGFloat, size: CGFloat) in let q = try scene.fields("Glyph", g), p = try q["position"].map { try scene.read($0) { try $0.point() } } ?? .zero
        return (p.x, p.y, try q["advance"].map { try scene.read($0) { try $0.float() } } ?? 0, try q["fontSize"].map { try scene.read($0) { try $0.float() } } ?? 0) }
      _ = old; start = Date(); guard let l = TextLayout(m) else { add("no layout"); return }; spent += Date().timeIntervalSince(start)
      add("laid out"); let fam = m.used.map(\.fontName).joined(separator: "+")
      func bad(_ why: String, _ e: CGFloat = 0, _ note: String = "") { add(why); if only.isEmpty || why.contains(only) { worst.append((e, i, why)); notes[i, default: ""] += " \(note)" } }
      guard stored.count == l.marks.count else { bad("differs: glyph count", 0, "file \(stored.count) ours \(l.marks.count) chars \(m.chars.count)"); return }
      if Swift.zip(stored, l.marks).contains(where: { abs($0.size - $1.size) > 0.01 }) { bad("file is stale: font size"); return }
      if Swift.zip(stored, l.marks).contains(where: { abs($0.adv - $1.advance) > 0.0005 }) { bad("other font version (letter widths differ)"); return }
      byFont[fam, default: (0, 0)].n += 1; add("comparable")
      let dx = Swift.zip(stored, l.marks).map { abs($0.x - $1.at.x) }.max() ?? 0, dy = Swift.zip(stored, l.marks).map { abs($0.y - $1.at.y) }.max() ?? 0
      errs += Swift.zip(stored, l.marks).map { hypot($0.x - $1.at.x, $0.y - $1.at.y) }; ys.append(max(dx, dy))
      let ls = try d["layoutSize"].map { try scene.read($0) { try $0.point() } } ?? .zero, sz = CGSize(width: ls.x, height: ls.y)
      if abs(sz.width - l.content.width) > 0.01 || abs(sz.height - l.content.height) > 0.01 { bad("layout size differs \(m.autoSize)", 0, "file \(sz) ours \(l.content)") }
      if abs(m.box.width - l.size.width) > 0.01 || abs(m.box.height - l.size.height) > 0.01 { bad("layer size differs \(m.autoSize)", 0, "layer \(m.box) ours \(l.size)") }
      if let v = d["truncationStartIndex"], try scene.read(v, { try $0.varint() }) != l.shown { bad("ellipsis place differs", 0, "file \(try scene.read(v, { try $0.varint() })) ours \(l.shown)") }
      let dec = try scene.items("Decoration", d["decorations"]).flatMap { try scene.fields("Decoration", $0)["rects"].map { try scene.read($0) { try $0.list { r in CGRect(x: try r.float(), y: try r.float(), width: try r.float(), height: try r.float()) } } } ?? [] }, own = l.decorations.flatMap(\.rects)
      if dec.count != own.count { bad("decoration count differs", 0, "file \(dec.count) ours \(own.count)") } else if let x = dec.first, let y = own.first { let e = max(abs(x.minX - y.minX), abs(x.minY - y.minY), abs(x.width - y.width), abs(x.height - y.height)); bad(e < 0.05 ? "decoration matches" : "decoration differs", e, "kind \(m.base.decoration) file \(x) ours \(y) baseline \(l.lines[0].baseline)") }
      let bl = try scene.items("Baseline", d["baselines"])
      if bl.count != l.listed.count { bad("line count differs", dy, "file \(bl.count) ours \(l.listed.count) version \(f["textUserLayoutVersion"]?.first ?? 0) \(m.text.debugDescription.suffix(30))") } else { for (b, q) in Swift.zip(bl, l.listed) { let g = try scene.fields("Baseline", b)
        func v(_ k: String) throws -> CGFloat { try g[k].map { try scene.read($0) { try $0.float() } } ?? 0 }
        if abs(try v("width") - q.width) > 0.05 { bad("line width differs", 0, "file \(try v("width")) ours \(q.width)"); break }; if abs(try v("lineY") - q.top) > 0.05 { bad("line top differs", 0, "file \(try v("lineY")) ours \(q.top) version \(f["textUserLayoutVersion"]?.first ?? 0)"); break }
        if abs(try v("lineHeight") - q.tall) > 0.05 { bad("line height differs", 0, "file \(try v("lineHeight")) ours \(q.tall)"); break }; if try g["endCharacter"].map({ try scene.read($0) { try $0.varuint() } }) != q.next { bad("line end differs", 0, "version \(f["textUserLayoutVersion"]?.first ?? 0)"); break }; if try v("lineAscent") != q.ascent { bad("line ascent differs"); break } } }
      if let v = d["logicalIndexToCharacterOffsetMap"] { let map = try scene.read(v) { try $0.list { try $0.float() } }, ours = l.offsets
        if map.count != ours.count { bad("offset count differs", 0, "file \(map.count) ours \(ours.count) chars \(m.chars.count)") } else if Swift.zip(map, ours).contains(where: { abs($0 - $1) > 0.05 }) { bad("offsets differ") } }
      if dx <= 0.05, dy <= 0.05 { byFont[fam]!.good += 1; add("within 0.05 px") } else if max(dx, dy) <= 0.5 { bad("within 0.5 px", max(dx, dy)) } else { bad(dx > dy ? "x off by more" : "y off by more", max(dx, dy), "version \(f["textUserLayoutVersion"]?.first ?? 0) max \(m.maxLines) \(m.truncates) shown \(l.shown)") }
    } }
    errs.sort(); ys.sort()
    func pc(_ v: [CGFloat], _ q: Double) -> String { v.isEmpty ? "-" : String(format: "%.4f", Double(v[min(v.count - 1, Int(Double(v.count) * q))])) }
    for (k, v) in t.sorted(by: { $0.value > $1.value }) { print(v, k) }
    print("glyphs compared", errs.count, "error px p50", pc(errs, 0.5), "p99", pc(errs, 0.99), "p99.9", pc(errs, 0.999), "max", pc(errs, 1)); print("layers, worst glyph: p50", pc(ys, 0.5), "p90", pc(ys, 0.9), "p99", pc(ys, 0.99))
    print(String(format: "layout time %.1f us each", spent / Double(max(t["laid out"] ?? 1, 1)) * 1e6)); for (k, v) in byFont.sorted(by: { $0.value.n > $1.value.n }).prefix(12) { print("  ", k, v.good, "of", v.n) }
    var given: [String: Int] = [:]
    for w in worst.shuffled() where given[w.2, default: 0] < verbose { given[w.2, default: 0] += 1; let m = try scene.textModel(w.1); print("[\(w.2)] #\(w.1) off", w.0, "align", m.alignH, m.alignV, "auto", m.autoSize, "box", m.box, "lh", m.base.line, "size", m.base.size, m.base.fontName, "styles", m.styles.count, m.text.prefix(50).debugDescription, notes[w.1] ?? "") }
    exit(0) }
  if a[2] == "textkern" {   // letter by letter: the gap in the file and in our layout, in 64ths of a pixel
    for n in a[3...] { let i = Int(n)!, f = try scene.fields("NodeChange", doc.bytes(i)), m = try scene.textModel(f), d = try scene.fields("DerivedTextData", f["derivedTextData"] ?? Data([0])), l = TextLayout(m)
      let g = try scene.items("Glyph", d["glyphs"]).map { g -> (CGPoint, CGFloat, Int?) in let q = try scene.fields("Glyph", g); return (try q["position"].map { try scene.read($0) { try $0.point() } } ?? .zero, try q["advance"].map { try scene.read($0) { try $0.float() } } ?? 0, try q["firstCharacter"].map { try scene.read($0) { try $0.varuint() } }) }
      print("#\(i)", m.base.size, m.base.spacing, m.base.features, "version", f["textUserLayoutVersion"].map { $0.first! } ?? 0, f["textExplicitLayoutVersion"].map { $0.first! } ?? 0, "font", f["fontVersion"].map { String(decoding: $0, as: UTF8.self) } ?? "", "trunc", d["truncationStartIndex"].map { Array($0) } ?? [], "box", m.box, "max", m.maxLines, m.truncates, "marks", g.count, l?.marks.count ?? -1, "lines", l?.lines.count ?? -1)
      let sp = m.base.spacing.units == 1 ? m.base.spacing.value : m.base.spacing.value / 100 * m.base.size
      for k in g.indices.dropLast() where g[k + 1].0.y == g[k].0.y { let c = g[k].2.map { String(m.chars[$0]) } ?? "...", o = l.flatMap { $0.marks.count == g.count ? $0.marks[k + 1].at.x - $0.marks[k].at.x : nil } ?? .nan
        print(String(format: "  %@ adv %.3f  file kern %.3f  ours %.3f", c, g[k].1 * m.base.size * 64, (g[k + 1].0.x - g[k].0.x - sp - g[k].1 * m.base.size) * 64, (o - sp - g[k].1 * m.base.size) * 64), terminator: "") }
      print() }
    exit(0) }
  if a[2] == "textdump" { for i in a[3...] { print("#\(i)", try scene.dump(node: Int(i)!, skip: ["fillGeometry", "strokeGeometry", "pluginData", "editInfo"]), "\n") }; exit(0) }
}
