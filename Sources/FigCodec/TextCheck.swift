import Foundation
import CoreGraphics
import CoreText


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
  if a[2] == "textfacts" {   // the parts of the schema text uses, and how companions of the text follow it
    for t in ["TextData", "TextLineData", "DerivedTextData", "DerivedTextLineData", "Glyph", "Baseline", "Decoration", "HyperlinkBox", "Hyperlink", "FontMetaData", "FontName", "FallbackFont", "TextAutoResize", "TextCase", "TextDecoration", "FontStyle", "LineHeight", "Number", "Vector", "Rect", "VariableDataMap", "VariableDataMapEntry", "VariableField", "NumberUnits", "TextAlignHorizontal"] {
      guard let d = doc.schema.index[t] else { print(t, "absent"); continue }
      print(t, "\(doc.schema.defs[d].kind)", doc.schema.defs[d].fields.map { "\($0.name):\($0.type >= 0 ? doc.schema.defs[$0.type].name : "\($0.type)")\($0.isArray ? "[]" : "")\(doc.schema.defs[d].kind.rawValue == 0 ? "=\($0.id)" : "")" }.joined(separator: " ").prefix(1500)) }
    var n: [String: Int] = [:], ex: [String: String] = [:], digests: [String: [String: Int]] = [:]
    for i in all { try autoreleasepool {
      let f = try scene.fields("NodeChange", doc.bytes(i)), m = try scene.textModel(f), name = scene.heads[i].name, auto = f["autoRename"].map { $0 != Data([0]) }
      let one = m.text.replacingOccurrences(of: "\n", with: " "), squeezed = one.split(separator: " ").joined(separator: " ")
      let k = "autoRename \(auto.map(String.init) ?? "absent") name " + (name == m.text ? "same" : name == one ? "one line" : name == squeezed ? "squeezed" : !name.isEmpty && one.hasPrefix(name) ? "prefix" : !name.isEmpty && squeezed.hasPrefix(name) ? "squeezed prefix" : "other")
      n[k, default: 0] += 1; if ex[k] == nil || (n[k]! < 4) { ex[k, default: ""] += " | \(name.debugDescription.prefix(130)) <- \(m.text.debugDescription.prefix(160))" }
      for q in ["variableConsumptionMap", "parameterConsumptionMap"] { if let v = f[q] { for e in try scene.items("VariableDataMapEntry", scene.fields("VariableDataMap", v)["entries"]) { let g = try scene.fields("VariableDataMapEntry", e); let z = try g["variableField"].map { try scene.read($0) { try $0.varuint() } } ?? -1
        n["\(q) \(doc.schema.index["VariableField"].flatMap { doc.schema.defs[$0].fields.first { $0.id == z }?.name } ?? "\(z)")", default: 0] += 1 } } }
      let d = try scene.fields("DerivedTextData", f["derivedTextData"] ?? Data([0]))
      for e in try scene.items("FontMetaData", d["fontMetaData"]) { let g = try scene.fields("FontMetaData", e); if let x = g["fontDigest"], let y = g["key"] { let who = try scene.read(y) { "\(try $0.string()) \(try $0.string())" }; digests[who, default: [:]][x.dropFirst().map { String(format: "%02x", $0) }.joined(), default: 0] += 1 } }
      if let g = try scene.items("Glyph", d["glyphs"]).first(where: { m.chars.first == " " && $0.count > 0 }) { let q = try scene.fields("Glyph", g); if let b = q["commandsBlob"] { let z = try scene.read(b) { try $0.varuint() }; n["blob of a space: \(doc.message[doc.blobs[z]].count) bytes", default: 0] += 1 } }
      if d["hyperlinkBoxes"] != nil, ex["links", default: ""].count < 1500 { ex["links", default: ""] += "\n   " + (try scene.items("HyperlinkBox", d["hyperlinkBoxes"]).prefix(2).map { b in try scene.read(b) { r in try scene.dump(doc.schema.index["HyperlinkBox"]!, &r, []) } }.joined(separator: ", ")) + " text \(m.text.prefix(30).debugDescription) lines \(try scene.items("Baseline", d["baselines"]).count)" }
      if let e = m.chars.firstIndex(where: { $0.value >= 0x1F300 }), ex["emoji", default: ""].count < 1500 { ex["emoji", default: ""] += "\n   " + m.text.prefix(20).debugDescription + " " + (try scene.items("Glyph", d["glyphs"]).dropFirst(max(0, e)).prefix(2).map { b in try scene.read(b) { r in try scene.dump(doc.schema.index["Glyph"]!, &r, []) } }.joined(separator: ", ")) }
    } }
    for (k, v) in n.sorted(by: { $0.key < $1.key }) { print(v, k, ex[k] ?? "") }; for k in ["links", "emoji"] { print(k, ex[k] ?? "none") }
    for (k, v) in digests.sorted(by: { $0.key < $1.key }) { print(k, v) }
    exit(0)
  }
  if a[2] == "textedit" {   // figtool file textedit out.fig [layers] : edits text layers of many kinds, exports, reopens and compares every record
    let out = URL(fileURLWithPath: a[3]), want = a.count > 4 ? Int(a[4])! : 60
    var picked: [String: [Int]] = [:], outline = (same: 0, near: 0, other: 0), seen = Set<Int>()
    for i in all where picked.values.reduce(0, { $0 + $1.count }) < want { try autoreleasepool {
      let f = try scene.fields("NodeChange", doc.bytes(i)), m = try scene.textModel(f); guard m.missingFonts.isEmpty, !m.hasLists, !m.chars.isEmpty else { return }
      var k = ["fixed", "auto width", "auto height"][min(m.autoSize, 2)] + " h\(m.alignH) v\(m.alignV)"; if !m.raw.isEmpty { k += " mixed" }; if m.sharesStyle { k += " shared style" }; if m.truncates { k += " cut" }; if m.chars.contains("\n") { k += " lines" }
      if picked[k, default: []].count < 2 { picked[k, default: []].append(i) }
      // Our outlines against the stored ones, letter by letter.
      if let l = TextLayout(m) { let g = try scene.items("Glyph", scene.fields("DerivedTextData", f["derivedTextData"] ?? Data([0]))["glyphs"]); guard g.count == l.marks.count else { return }
        for (d, q) in Swift.zip(g, l.marks) { guard let b = try scene.fields("Glyph", d)["commandsBlob"].map({ try scene.read($0) { try $0.varuint() } }), seen.insert(b).inserted, let s = q.shape else { continue }
          let u = CGFloat(CTFontGetUnitsPerEm(s.font)), mine = Scene.record(CTFontCreatePathForGlyph(CTFontCreateCopyWithAttributes(s.font, u, nil, nil), s.glyph, nil), u), file = doc.message.subdata(in: doc.blobs[b])
          if mine == file { outline.same += 1 } else { let p = Painter(scene, zip), x = p.path(b)?.boundingBoxOfPath ?? .null, y = p.path(doc.addBlob(record: mine))?.boundingBoxOfPath ?? .null
            if x == y || abs(x.minX - y.minX) + abs(x.maxX - y.maxX) + abs(x.minY - y.minY) + abs(x.maxY - y.maxY) < 0.004 { outline.near += 1 } else { outline.other += 1; if outline.other < 40 { print("outline differs", m.style(q.style).fontName, m.chars[q.char ?? 0], "file", file.count, "ours", mine.count, file.prefix(24).map { String(format: "%02x", $0) }.joined(), mine.prefix(24).map { String(format: "%02x", $0) }.joined(), x, y) } } } } } } }
    print("letter outlines: identical \(outline.same), same box \(outline.near), different \(outline.other)")
    var after: [Int: (TextModel, Props)] = [:], undone = 0; let list = picked.values.flatMap { $0 }.sorted()
    for (k, i) in list.enumerated() {
      let n = try scene.layer(i), first = doc.bytes(i); var m = try scene.textModel(i)
      let old = scene.state(n)
      switch k % 7 {
      case 0: m.replace(m.chars.count..<m.chars.count, with: " and more", style: m.ids.last ?? 0)
      case 1: m.replace(0..<min(3, m.chars.count), with: "New\nstart ", style: m.ids[0])
      case 2: m.replace(m.chars.count / 2..<m.chars.count / 2, with: "\u{00e9}\u{4e2d}\u{1F600}", style: m.ids[m.chars.count / 2])
      case 3: try scene.restyle(&m, 0..<max(1, m.chars.count / 2), .size(m.base.size + 5))
      case 4: try scene.restyle(&m, nil, .spacing(.init(4, 2))); try scene.restyle(&m, nil, .line(.init(30, 1)))
      case 5: try scene.restyle(&m, 0..<1, .color([1, 0, 0, 1])); m.replace(0..<0, with: "Q", style: m.ids[0])
      default: m.replace(0..<m.chars.count, with: "", style: 0) }
      try scene.write(n, m); scene.restore(n, old); if doc.bytes(i) == first { undone += 1 }
      try scene.write(n, m); after[i] = (try scene.textModel(i), n.p)
    }
    print("undo gives back the same bytes:", undone, "of", list.count)
    let made = try scene.createText({ var m = TextModel(); m.base.family = "Helvetica"; m.replace(0..<0, with: "Made in Tern", style: 0); m.autoSize = 1; return m }(), in: scene.page(0), at: CGPoint(x: 5, y: 6))
    try scene.export(from: zip, to: out)
    let d2 = try FigDocument(canvas: Archive(out).read("canvas.fig")!), s2 = try Scene(d2)
    var touched = 0, wrong = 0, good = 0; for k in doc.nodes.indices where d2.message[d2.nodes[k]] != doc.message[doc.nodes[k]] { touched += 1; if after[k] == nil { wrong += 1 } }
    let blobs = doc.blobs.indices.allSatisfy { d2.message[d2.blobs[$0]] == doc.message[doc.blobs[$0]] }
    for (i, (m, p)) in after { let q = try s2.textModel(i), r = try s2.layer(i).p, l = TextLayout(q)!
      let g = r.glyphs ?? [], okBlobs = g.allSatisfy { $0.emoji.isEmpty ? $0.blob >= 0 && $0.blob < d2.blobs.count : true }
      if q.text == m.text, q.ids == m.ids, q.styles == m.styles, q.base == m.base, r.size == p.size, r.transform == p.transform, g.count == p.glyphs?.count ?? 0, okBlobs, abs((r.size?.width ?? 0) - l.size.width) < 0.01, abs((r.size?.height ?? 0) - l.size.height) < 0.01 { good += 1 } else { print("WRONG #\(i)", q.text == m.text, q.ids == m.ids, q.styles == m.styles, q.base == m.base, r.size == p.size, g.count, okBlobs, l.size, r.size ?? .zero) } }
    let new = try s2.layer(doc.nodes.count), same = new.p.text == "Made in Tern" && new.p.size == made.p.size
    print("kinds: \(picked.count), edited: \(list.count), read back right: \(good) | records changed: \(touched), of those not edited: \(wrong) | old outlines unchanged: \(blobs), outlines \(doc.blobs.count) -> \(d2.blobs.count) | records \(doc.nodes.count) -> \(d2.nodes.count), new layer reads back: \(same)")
    print(try s2.dump(node: doc.nodes.count, skip: []).prefix(2500)); exit(0)
  }
  if a[2] == "textdiff" {   // figtool file textdiff exported.fig : which records and outlines differ
    let d2 = try FigDocument(canvas: Archive(URL(fileURLWithPath: a[3])).read("canvas.fig")!), s2 = try Scene(d2)
    for k in d2.nodes.indices where k >= doc.nodes.count || d2.message[d2.nodes[k]] != doc.message[doc.nodes[k]] {
      let new = try s2.fields("NodeChange", d2.bytes(k)), old = k < doc.nodes.count ? try scene.fields("NodeChange", doc.bytes(k)) : [:]
      print(k < doc.nodes.count ? "changed" : "added", "#\(k)", s2.heads[k].name.debugDescription, "fields:", Set(new.keys).union(old.keys).filter { new[$0] != old[$0] }.sorted().joined(separator: ", ").prefix(500)) }
    print("records \(doc.nodes.count) -> \(d2.nodes.count), outlines \(doc.blobs.count) -> \(d2.blobs.count), old outlines unchanged:", doc.blobs.indices.allSatisfy { d2.message[d2.blobs[$0]] == doc.message[doc.blobs[$0]] }); exit(0)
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
  if a[2] == "textlines" {   // lines under and through letters as the file keeps them, in numbers only: where they stand, how thick they are, and where they stop beside a letter
    var t: [String: Int] = [:]; func add(_ k: String) { t[k, default: 0] += 1 }
    for i in all { try autoreleasepool {
      let f = try scene.fields("NodeChange", doc.bytes(i)); for q in try scene.items("TextLineData", scene.fields("TextData", f["textData"] ?? Data([0]))["lines"]) { let x = try scene.fields("TextLineData", q); add("directions " + ["sourceDirectionality", "directionality", "directionalityIntent"].map { x[$0].map { "\(Array($0))" } ?? "-" }.joined(separator: " ")) }
      guard let dt = f["derivedTextData"] else { return }; let d = try scene.fields("DerivedTextData", dt)
      let kept = try scene.items("Decoration", d["decorations"]).flatMap { try scene.fields("Decoration", $0)["rects"].map { try scene.read($0) { try $0.list { r in CGRect(x: try r.float(), y: try r.float(), width: try r.float(), height: try r.float()) } } } ?? [] }
      guard !kept.isEmpty else { return }; let m = try scene.textModel(f), skip = f["textDecorationSkipInk"].map { Array($0) } ?? []
      guard m.missingFonts.isEmpty, let l = TextLayout(m) else { add("not here"); return }; let own = l.decorations.flatMap(\.rects), kinds = Set(m.used.map(\.decoration)).sorted(); add("kinds \(kinds) skip \(skip) file \(kept.count == own.count ? "as ours" : kept.count > own.count ? "more parts" : "fewer parts")")
      guard kept.count > 1, a.count > 3 else { return }
      for y in Set(own.map(\.minY)).sorted() { let row = own.filter { $0.minY == y }, o = row.reduce(row[0]) { $0.union($1) }, r = kept.filter { abs($0.midY - o.midY) < 2 && $0.minX >= o.minX - 3 && $0.maxX <= o.maxX + 3 }.sorted { $0.minX < $1.minX }; guard r.count > 1 else { continue }
        print("size \(m.base.size) line y \(r[0].minY - o.minY) height \(r[0].height) ours \(o.height) starts \(r[0].minX - o.minX) ends \(r.last!.maxX - o.maxX)")
        for (x, y) in Swift.zip(r, r.dropFirst()) { let q = own.filter { abs($0.midY - o.midY) < 0.01 }.sorted { $0.minX < $1.minX }, m = (x.maxX + y.minX) / 2, a = q.last { $0.maxX < m }?.maxX, b = q.first { $0.minX > m }?.minX; print("  gap \(x.maxX) to \(y.minX), ours off by \(a.map { "\($0 - x.maxX)" } ?? "none") and \(b.map { "\($0 - y.minX)" } ?? "none")") } } } }
    for (k, v) in t.sorted(by: { $0.value > $1.value }) { print(v, k) }
    exit(0) }
  if a[2] == "textdump" { for i in a[3...] { print("#\(i)", try scene.dump(node: Int(i)!, skip: ["fillGeometry", "strokeGeometry", "pluginData", "editInfo"]), "\n") }; exit(0) }
}
extension Scene {
  /// Which fields two versions of a layer's record don't have in common, for tests that find a difference.
  public func unlike(_ a: Data?, _ b: Data?) -> [String] {
    let x = a.flatMap { try? fields("NodeChange", $0) } ?? [:], y = b.flatMap { try? fields("NodeChange", $0) } ?? [:]
    return Set(x.keys).union(y.keys).filter { x[$0] != y[$0] }.sorted().map { "\($0) \(x[$0]?.count ?? -1)/\(y[$0]?.count ?? -1)" } }
}
