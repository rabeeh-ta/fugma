import Foundation
import FigCodec

/// figtool file partsurvey : what copies change on lines and shapes inside them, and what scaled copies hold. Only counts and measures are told.
func partSurvey(_ s: Scene) throws {
  var t: [String: Int] = [:], some: [String: [String]] = [:]; func add(_ k: String, _ more: String = "") { t[k, default: 0] += 1; if !more.isEmpty, some[k, default: []].count < 6 { some[k, default: []].append(more) } }
  var kinds: [String: String] = [:], at: [String: Int] = [:], copies: [Int] = [], slots: [Int] = []
  for i in 0..<s.total() where !s.isGone(i) { let k = s.kind(i); try autoreleasepool { let f = try s.fields(i, ["guid", "overrideKey", "isSlotContent"]); if let g = f["guid"] as? String { kinds[g] = k; at[g] = i }; if let g = f["overrideKey"] as? String, kinds[g] == nil { kinds[g] = k }; if f["isSlotContent"] as? Bool == true { slots.append(i) } }; if k == "INSTANCE" { copies.append(i) } }
  func way(_ e: [String: Any]) -> [String] { ((e["guidPath"] as? [String: Any])?["guids"] as? [Any])?.map { "\($0)" } ?? [] }
  let shapes: Set<String> = ["LINE", "STAR", "REGULAR_POLYGON", "ELLIPSE", "VECTOR"], paint: Set<String> = ["fillPaints", "strokePaints", "opacity", "visible", "styleIdForFill", "styleIdForStrokeFill", "size", "guidPath", "overrideLevel", "name"]
  let text: Set<String> = ["fontSize", "lineHeight", "letterSpacing", "paragraphSpacing", "effects", "strokeWeight", "dashPattern", "cornerRadius", "stackSpacing", "stackHorizontalPadding", "stackVerticalPadding", "stackPaddingRight", "stackPaddingBottom", "minSize", "maxSize", "layoutGrids", "cornerSmoothing", "textData"]
  for i in copies { try autoreleasepool {
    let f = try s.fields(i, ["symbolData", "derivedSymbolData", "componentPropAssignments", "size", "effects", "strokeWeight", "cornerRadius", "stackSpacing", "dashPattern"]), d = f["symbolData"] as? [String: Any] ?? [:], over = d["symbolOverrides"] as? [[String: Any]] ?? [], drawn = f["derivedSymbolData"] as? [[String: Any]] ?? []
    let k = (d["uniformScaleFactor"] as? NSNumber)?.doubleValue ?? 1, scaled = abs(k - 1) > 1e-4; if scaled { add("scaled copies") }
    for e in over { let p = way(e), type = p.last.flatMap { kinds[$0] } ?? "?"
      if shapes.contains(type) { for x in e.keys where !paint.contains(x) { add("OVER \(type) \(x)", ["strokeCap", "strokeWeight", "strokeAlign", "count", "starInnerScale", "arcData", "strokeJoin"].contains(x) ? "\(e[x]!)".prefix(60).description : "") }
        if type == "LINE" { let q = drawn.first { way($0) == p }; add("OVER LINE with drawn " + (q.map { $0.keys.sorted().filter { $0 != "guidPath" }.joined(separator: ",") } ?? "nothing") + " changes " + e.keys.sorted().filter { !["guidPath", "overrideLevel"].contains($0) }.joined(separator: ",")) } }
      if scaled { for x in e.keys where text.contains(x) || x == "overriddenSymbolID" || x == "componentPropAssignments" { add("SCALED over \(p.count > 1 ? "deep " : "")\(x)", x == "fontSize" || x == "strokeWeight" || x == "stackSpacing" ? { let q = drawn.first { way($0) == p }, m = ((q?["derivedTextData"] as? [String: Any])?["fontMetaData"] as? [[String: Any]])?.first; let g = ((q?["derivedTextData"] as? [String: Any])?["glyphs"] as? [[String: Any]])?.first?["fontSize"]; return "k \(k) says \(e[x]!) drawn \(g.map { "\($0)" } ?? "-") line \(m?["fontLineHeight"].map { "\($0)" } ?? "-")" }() : "") } } }
    // Effects are told twice, on the record and among the overrides: in which measure is each?
    if scaled, let mine = (f["effects"] as? [[String: Any]])?.first { for e in over where way(e).count <= 1 { if let o = (e["effects"] as? [[String: Any]])?.first { func num(_ d: [String: Any], _ k: String) -> Double { (d[k] as? NSNumber)?.doubleValue ?? 0 }
      let a = num(mine, "radius"), b = num(o, "radius"), g = ((f["symbolData"] as? [String: Any])?["symbolID"]).map { "\($0)" } ?? "-"; add("SCALED effects twice", String(format: "k %.3f record/override %.3f, own path %@", k, b == 0 ? 0 : a / b, way(e).isEmpty || way(e).last == g ? "yes" : "no")) } } }
    if scaled { for x in ["effects", "strokeWeight", "cornerRadius", "stackSpacing", "dashPattern"] where f[x] != nil { add("SCALED record \(x)") }
      for a in f["componentPropAssignments"] as? [[String: Any]] ?? [] { let v = ((a["varValue"] as? [String: Any])?["value"] as? [String: Any]) ?? [:]; add("SCALED set " + v.keys.sorted().joined(separator: ","))
        if let c = v["slotContentIdValue"] { let g = (c as? [String: Any])?["guid"].map { "\($0)" } ?? "\(c)"; let z = at[g].flatMap { try? s.fields($0, ["size", "stackSpacing", "uniformScaleFactor"]) }; add("SCALED slot contents", "k \(k) contents \(z.map { "\($0)" } ?? "?")") } } } } }
  // Texts and sizes in scaled copies: the measure of what is changed, and of what was worked out from it.
  var keyed = at; for i in 0..<s.total() where !s.isGone(i) && s.kind(i) != "INSTANCE" { try autoreleasepool { if let g = try s.fields(i, ["overrideKey"])["overrideKey"] as? String, keyed[g] == nil { keyed[g] = i } } }
  for i in copies { try autoreleasepool {
    let f = try s.fields(i, ["symbolData", "derivedSymbolData"]), d = f["symbolData"] as? [String: Any] ?? [:], k = (d["uniformScaleFactor"] as? NSNumber)?.doubleValue ?? 1; guard abs(k - 1) > 1e-4 else { return }
    let same = ["strokeWeight", "stackSpacing", "cornerRadius", "stackHorizontalPadding", "stackVerticalPadding"], mine = try s.fields(i, Set(same)), main = try d["symbolID"].flatMap { at["\($0)"] }.map { try s.fields($0, Set(same)) }
    for x in same { if let a = (mine[x] as? NSNumber)?.doubleValue, let b = (main?[x] as? NSNumber)?.doubleValue, a > 0, b > 0 { add("SCALED record \(x) against the component's: " + (abs(a / b - k) < 0.02 ? "times k" : abs(a / b - 1) < 0.02 ? "the same" : "other")) } }
    let over = d["symbolOverrides"] as? [[String: Any]] ?? [], drawn = f["derivedSymbolData"] as? [[String: Any]] ?? []; func n(_ v: Any?) -> Double { (v as? NSNumber)?.doubleValue ?? 0 }
    func sort(_ r: Double, _ k: Double) -> String { abs(r - 1) < 0.02 && abs(k - 1) < 0.02 ? "too close to tell" : abs(r - k) < 0.02 ? "times k" : abs(r - 1) < 0.02 ? "the same" : "other" }
    for e in over { let p = way(e), q = drawn.first { way($0) == p }
      if let z = e["size"] as? [String: Any], let w = q?["size"] as? [String: Any] { add("SCALED size: drawn against changed, \(p.count > 1 ? "deep" : "one step"), \(p.last.flatMap { kinds[$0] } ?? "?"): " + sort(n(w["x"]) / max(n(z["x"]), 0.001), k)) }
      if let x = e["textData"] as? [String: Any] { add("SCALED words with " + x.keys.sorted().joined(separator: ",")); for r in x["styleOverrideTable"] as? [[String: Any]] ?? [] { add("SCALED words style " + r.keys.sorted().joined(separator: ",")) }
        add("SCALED words beside: " + (q.map { $0.keys.sorted().joined(separator: ",") } ?? "nothing")); add("SCALED words, entry has " + e.keys.sorted().joined(separator: ",")) } }
    for q in drawn { guard let g = ((q["derivedTextData"] as? [String: Any])?["glyphs"] as? [[String: Any]])?.first, let l = way(q).last.flatMap({ keyed[$0] }) else { continue }; let z = try s.fields(l, ["fontSize"])["fontSize"]; guard n(z) > 0 else { continue }
      add("SCALED letters against the component's size, \(way(q).count > 1 ? "deep" : "one step"): " + sort(n(g["fontSize"]) / n(z), k)) } } }
  // Whether texts and rows in copies come out here as the file has them, in scaled ones and, to compare with, in some of the others.
  var others = 0; for i in copies { try autoreleasepool {
    let d = try s.fields(i, ["symbolData"])["symbolData"] as? [String: Any] ?? [:], k = (d["uniformScaleFactor"] as? NSNumber)?.doubleValue ?? 1, scaled = abs(k - 1) > 1e-4; if !scaled { others += 1; if others > 1500 { return } }
    let n = try s.layer(i), kind = scaled ? "SCALED" : "PLAIN"; var todo = [n], seen = 0
    while let q = todo.popLast(), seen < 400 { seen += 1; todo += q.children
      if q.p.type == "TEXT", q.insideInstance, !(q.p.glyphs ?? []).isEmpty, let z = q.p.size, let m = try? s.textModel(q), m.missingFonts.isEmpty, !m.hasLists, !m.trims, let l = TextLayout(m) { let g = q.grown
        func ok(_ a: CGSize, _ by: CGFloat, _ t: CGFloat = 0.6) -> Bool { abs(a.width * by - z.width) < t && abs(a.height * by - z.height) < t }
        add("\(kind) text set here: \(ok(l.size, g) ? "as in the file" : "another size")")
        if scaled { var b = m; func up(_ s: TextStyle) -> TextStyle { var s = s; s.size *= g; if s.line.units == 1 { s.line = .init(s.line.value * g, 1) }; if s.spacing.units == 1 { s.spacing = .init(s.spacing.value * g, 1) }; return s }
          b.base = up(b.base); b.styles = b.styles.mapValues(up); b.box = CGSize(width: b.box.width * g, height: b.box.height * g); b.paragraphGap *= g; b.indent *= g
          let large = TextLayout(b).map { ok($0.size, 1) } ?? false, w = l.size.width * g - z.width, h = l.size.height * g - z.height
          add("SCALED text, sizing \(m.autoSize), line \(m.base.line.units): \(ok(l.size, g) ? "times k" : "not times k"), \(large ? "set at the drawn size" : "not set at the drawn size")")
          if !ok(l.size, g) { add("SCALED text off by: width \(abs(w) < 0.6 ? "0" : abs(w) < 2 ? "under 2" : "more"), height \(abs(h) < 0.6 ? "0" : abs(h) < 2 ? "under 2" : "more"), \(w > 0 ? "wider" : "narrower") here, factor \(g > 1 ? "above" : "below") 1") } } }
      if q.p.stack == 1 || q.p.stack == 2, q.p.size != nil { let r = s.layout(q, width: q.p.size!.width, height: q.p.size!.height, careful: false); add("\(kind) row arranged here: \(r.layers.isEmpty ? "as in the file" : "another way")") } } } }
  add("slot contents"); t["slot contents"] = slots.count
  // Sets of variants: what is shared between variants, what a variant writes for a property, and components that look as if they came out of a set.
  var set: [Int: Int] = [:], keys: [Int: [String: Set<Int>]] = [:]; let more: Set = ["parentIndex", "isStateGroup", "name", "overrideKey", "componentPropDefs", "variantPropSpecs", "guid"]
  var up: [Int: (home: String, f: [String: Any])] = [:]
  for i in 0..<s.total() where !s.isGone(i) { let k = s.kind(i); guard k != "INSTANCE" else { continue }; try autoreleasepool { let f = try s.fields(i, more), home = "\((f["parentIndex"] as? [String: Any])?["guid"] ?? "")"
    up[i] = (home, f.filter { $0.key == "overrideKey" }); if k == "SYMBOL" { let inSet = try at[home].map { try s.fields($0, ["isStateGroup"])["isStateGroup"] as? Bool == true } ?? false; if inSet { set[i] = at[home] }
      let defs = f["componentPropDefs"] as? [[String: Any]] ?? []; for d in defs { add("DEF \(inSet ? "variant" : "single") \(d["parentPropDefId"] != nil ? "child" : "own") " + d.keys.sorted().joined(separator: ",")) }
      if !inSet { add("SINGLE"); if (f["name"] as? String ?? "").contains("=") { add("SINGLE with = in its name") }; if let l = f["variantPropSpecs"] as? [[String: Any]] { add("SINGLE with variantPropSpecs")
        // Only the pattern of its name: how many parts, and whether they are the values it had.
        let n = (f["name"] as? String ?? "").components(separatedBy: "/").map { $0.trimmingCharacters(in: .whitespaces) }, v = l.compactMap { $0["value"] as? String }; add("SINGLE from a set", "\(n.count) parts, \(v.count) values, the name ends in them \(Array(n.suffix(v.count)) == v), commas \(n.last?.components(separatedBy: ",").count ?? 0), values in it \(v.filter { x in n.contains { $0.localizedCaseInsensitiveContains(x) } }.count), specs \(l.first?.keys.sorted().joined(separator: ",") ?? "")") } } else { add("VARIANT"); if f["variantPropSpecs"] == nil { add("VARIANT without variantPropSpecs") } } } } }
  // A component that left its set: is its name the name of the set with its values behind it, and what does it keep?
  var owner: [String: (set: Int, order: Int)] = [:]; for i in 0..<s.total() where !s.isGone(i) && s.kind(i) == "FRAME" { try autoreleasepool { let f = try s.fields(i, ["isStateGroup", "componentPropDefs"]); if f["isStateGroup"] as? Bool == true { for (n, d) in (f["componentPropDefs"] as? [[String: Any]] ?? []).enumerated() { owner["\(d["id"] ?? "")"] = (i, n) } } } }
  for i in 0..<s.total() where !s.isGone(i) && s.kind(i) == "SYMBOL" && set[i] == nil { try autoreleasepool { let f = try s.fields(i, ["name", "variantPropSpecs", "componentPropDefs", "parentIndex", "key", "version"]); guard let l = f["variantPropSpecs"] as? [[String: Any]] else { return }
    let of = l.map { owner["\($0["propDefId"] ?? "")"] }, parts = (f["name"] as? String ?? "").components(separatedBy: "/"), values = Swift.zip(of, l).sorted { ($0.0?.order ?? 0) < ($1.0?.order ?? 0) }.compactMap { $0.1["value"] as? String }, name = try of.compactMap { $0 }.first.map { try s.fields($0.set, ["name"])["name"] as? String ?? "" }
    let up = "\((f["parentIndex"] as? [String: Any])?["guid"] ?? "")", defs = f["componentPropDefs"] as? [[String: Any]] ?? []
    add("LEFT a set", "set found \(name != nil), on \(at[up].map { s.kind($0) } ?? "?") hidden page \(at[up].map { (try? s.fields($0, ["internalOnly"])["internalOnly"] as? Bool) == true } ?? false), name is set/values \(name.map { n in parts.joined(separator: "/") == ([n] + values).joined(separator: "/") } ?? false), begins with it \(name.map { parts.joined(separator: "/").hasPrefix($0) } ?? false), spaces \(parts.contains { $0.hasPrefix(" ") || $0.hasSuffix(" ") }), values equal parts \(values.filter(parts.contains).count) of \(values.count), defs \(defs.count) with parent \(defs.filter { $0["parentPropDefId"] != nil }.count)") } }
  for (i, u) in up { var k = i, n = 0; while let q = up[k].flatMap({ at[$0.home] }), n < 60 { n += 1; if let z = set[q] { let key = u.f["overrideKey"].map { "\($0)" }; add(key == nil ? "LAYER in variant without key" : "LAYER in variant with key"); if let key { keys[z, default: [:]][key, default: []].insert(q) }; break }; k = q } }
  for l in keys.values { for v in l.values { add(v.count > 1 ? "KEY shared by variants" : "KEY in one variant") } }
  for (k, v) in t.sorted(by: { $0.key < $1.key }) { print(v, k, some[k].map { "e.g. " + $0.joined(separator: " | ") } ?? "") }
}
